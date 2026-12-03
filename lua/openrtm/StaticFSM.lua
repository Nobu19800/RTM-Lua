---------------------------------
--! @file StaticFSM.lua
--! @brief 階層状態とコンテキスト別イベントキューを管理する状態機械
--! @class StaticFSM
---------------------------------

local StaticFSM = {}

-- 状態の親子関係を検証し初期状態に遷移する
-- @param states 状態定義
-- @param initial 初期状態名
-- @param context 通知先となるRTC（省略可）
-- @return 状態機械
function StaticFSM.new(states, initial, context)
	assert(type(states) == "table" and states[initial], "invalid initial FSM state")
	local machine = {state = nil, context = context, _queue = {}, _head = 1, _tail = 0}

	-- RTCが通知を実装している場合にアクションを通知する
	-- @param stage preまたはpost
	-- @param action アクション名
	-- @param name 状態名
	local function notify(stage, action, name)
		if context and context.notifyFsmAction then context:notifyFsmAction(stage, action, name) end
	end

	-- アクションの前後通知の間でコールバックを呼び出す
	-- @param action アクション名
	-- @param callback 状態アクション（nil可）
	-- @param ... アクションの引数
	local function invoke(action, callback, ...)
		notify("pre", action, machine.state)
		if callback then callback(machine, ...) end
		notify("post", action, machine.state)
	end

	-- 状態から親方向にたどり、欠落や循環がないか検証する
	-- @param name 状態名
	-- @return 指定状態から親方向に並べた状態名の一覧
	local function ancestry(name)
		local path, seen = {}, {}
		while name do
			assert(states[name] and not seen[name], "invalid FSM state hierarchy: " .. tostring(name))
			path[#path + 1] = name
			seen[name] = true
			name = states[name].parent
		end
		return path
	end

	for name in pairs(states) do
		ancestry(name)
	end

	-- 共通祖先を維持し、必要な退出・入場・初期化アクションを実行する
	-- @param target 遷移先の状態名
	-- @param ... 状態アクションの引数
	function machine:transition(target, ...)
		assert(states[target], "unknown FSM state: " .. tostring(target))
		notify("pre", "STATE_CHANGE", self.state or target)
		local oldPath = ancestry(self.state)
		local newPath = ancestry(target)
		local exit, enter = #oldPath, #newPath
		while exit > 0 and enter > 0 and oldPath[exit] == newPath[enter] do
			exit, enter = exit - 1, enter - 1
		end
		if self.state == target then
			exit, enter = 1, 1
		end
		for index = 1, exit do
			self.state = oldPath[index]
			invoke("EXIT", states[self.state].onExit, ...)
		end
		for index = enter, 1, -1 do
			self.state = newPath[index]
			invoke("ENTRY", states[self.state].onEntry, ...)
		end
		self.state = target
		invoke("INIT", states[target].onInit, ...)
		notify("post", "STATE_CHANGE", self.state)
	end

	-- 現在状態から親方向へイベントハンドラを検索して実行する
	-- @param event イベント名
	-- @param ... ハンドラの引数
	-- @return ハンドラが見つかった場合true
	function machine:dispatch(event, ...)
		for _, name in ipairs(ancestry(self.state)) do
			local handlers = states[name].events
			local handler = handlers and handlers[event]
			if handler then
				notify("pre", "DO", self.state)
				local target = handler
				if type(handler) == "function" then
					target = handler(self, ...)
				end
				notify("post", "DO", self.state)
				if target then
					self:transition(target, ...)
				end
				return true
			end
		end
		return false
	end

	-- 状態機械のイベントキューにイベントを追加する
	-- @param event イベント名
	-- @param data イベントの値
	-- @param contextId 処理を許す実行コンテキストID（nilで制限なし）
	function machine:post(event, data, contextId)
		self._tail = self._tail + 1
		self._queue[self._tail] = {name = event, data = data, contextId = contextId}
	end

	-- イベント処理時に実行するコールバックをキューに追加する
	-- @param callback 実行する関数
	-- @param data コールバックの引数
	function machine:postCallback(callback, data)
		self._tail = self._tail + 1
		self._queue[self._tail] = {callback = callback, data = data}
	end

	-- 状態機械が所属するRTCを取得する
	-- @return RTC
	function machine:getComp()
		return self.context
	end

	-- 呼び出し時点のイベントを処理し、別コンテキスト用のイベントを残す
	-- @param contextId 実行中のコンテキストID
	function machine:run(contextId)
		local last = self._tail
		while self._head <= last do
			local event = self._queue[self._head]
			self._queue[self._head] = nil
			self._head = self._head + 1
			if event.callback then
				event.callback(event.data)
			elseif event.contextId == nil or event.contextId == contextId then
				self:dispatch(event.name, event.data)
			else
				self:post(event.name, event.data, event.contextId)
			end
		end
		if self._head > self._tail then
			self._head, self._tail = 1, 0
		end
	end

	machine.run_event = machine.run

	machine:transition(initial)
	return machine
end

return StaticFSM
