---------------------------------
--! @file CSPManager.lua
--! @brief 複数のCSPポートをまとめて選択するマネージャ
--! @class CSPManager
---------------------------------

local Timer = require "openrtm.Timer"
local socket = require "socket.core"
local CSPManager = {}

-- 入力・出力ポートの選択を管理するマネージャを生成する
-- @return CSPマネージャ
function CSPManager.new()
	local obj = {_inputs = {}, _outputs = {}, _next = 1}

	-- 重複していないポートを一覧に登録する
	-- @param ports ポート一覧
	-- @param port 登録するポート
	local function add(ports, port)
		for _, current in ipairs(ports) do
			if current == port then return end
		end
		ports[#ports + 1] = port
	end
	-- ポートを一覧から削除する
	-- @param ports ポート一覧
	-- @param port 削除するポート
	local function remove(ports, port)
		for index, current in ipairs(ports) do
			if current == port then table.remove(ports, index); return end
		end
	end

	-- 入力ポートを登録する
	-- @param port 入力ポート
	function obj:addInPort(port) add(self._inputs, port) end
	-- 出力ポートを登録する
	-- @param port 出力ポート
	function obj:addOutPort(port) add(self._outputs, port) end
	-- 入力ポートの登録を解除する
	-- @param port 入力ポート
	function obj:removeInPort(port) remove(self._inputs, port) end
	-- 出力ポートの登録を解除する
	-- @param port 出力ポート
	function obj:removeOutPort(port) remove(self._outputs, port) end

	-- 進行中の選択と選択済みポートの予約を取り消す
	function obj:releaseSelection()
		if self._selecting then self._selecting.cancelled = true end
		local selected = self._selected
		self._selected = nil
		if selected and selected.releaseSelection then selected:releaseSelection() end
	end

	-- 登録順を巡回して通信可能なポートを1つ選択する
	-- @param timeout 待ち時間［秒］（省略時は待機しない）
	-- @return 選択の成否、選択した出力ポート、選択した入力ポート
	function obj:select(timeout)
		if self._selecting then return false, nil, nil end
		self:releaseSelection()
		local deadline = socket.gettime() + math.max(0, timeout or 0)
		local ticket = {deadline = deadline}
		self._selecting = ticket
		local inputs, outputs = {}, {}
		for _, input in ipairs(self._inputs) do
			inputs[#inputs + 1] = input
			if input.armSelection then input:armSelection(ticket) end
		end
		for _, output in ipairs(self._outputs) do outputs[#outputs + 1] = output end
		-- 探索中の入力予約を解除し、選択結果を確定する
		-- @param output 選択した出力ポート
		-- @param input 選択した入力ポート
		-- @return 選択の成否と選択した各ポート
		local function finish(output, input)
			self._selecting = nil
			for _, port in ipairs(inputs) do
				if port.disarmSelection then port:disarmSelection(ticket) end
			end
			if not input or not ticket.bytes then ticket.cancelled = true end
			self._selected = input or output
			return self._selected ~= nil, output, input
		end
		repeat
			local count = #inputs + #outputs
			for offset = 0, count - 1 do
				local index = (self._next + offset - 1) % count + 1
				local input = inputs[index]
				local output = outputs[index - #inputs]
				local port = input or output
				-- Once a sender claims the shared ticket, finish that rendezvous
				-- before choosing any other input or output.
				if not ticket.cancelled and (not ticket.connector or input) and port:select(ticket) then
					if not ticket.cancelled and (not ticket.connector or (input and input._cspSelected == ticket)) then
						self._next = index % count + 1
						return finish(output, input)
					end
					if port.releaseSelection then port:releaseSelection() end
				end
			end
			local remaining = deadline - socket.gettime()
			if remaining <= 0 or ticket.cancelled then break end
			Timer.sleep(math.min(remaining, 0.01))
		until socket.gettime() >= deadline
		return finish(nil, nil)
	end

	return obj
end

-- ポートにマネージャへの登録・解除処理を追加する
-- @param port 対象ポート
-- @param direction InまたはOut
-- @param manager 登録先（nil可）
-- @return 拡張したポート
function CSPManager.attach(port, direction, manager)
	local add = "add" .. direction .. "Port"
	local remove = "remove" .. direction .. "Port"
	-- 登録先のマネージャを変更する
	-- @param nextManager 新しい登録先（nilで解除）
	function port:setManager(nextManager)
		self:releaseManager()
		self._cspManager = nextManager
		if nextManager then nextManager[add](nextManager, self) end
	end
	-- 現在のマネージャからポートを登録解除する
	function port:releaseManager()
		if self._cspManager then
			if self.releaseSelection then self:releaseSelection() end
			self._cspManager[remove](self._cspManager, self)
			self._cspManager = nil
		end
	end
	port:setManager(manager)
	return port
end

return CSPManager
