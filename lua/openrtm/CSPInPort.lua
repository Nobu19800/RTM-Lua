---------------------------------
--! @file CSPInPort.lua
--! @brief CSPで選択できる入力ポート
--! @class CSPInPort
---------------------------------

local InPort = require "openrtm.InPort"
local CSPManager = require "openrtm.CSPManager"
local DataPortStatus = require "openrtm.DataPortStatus"
local CSPInPort = {}

-- CSP入力ポートを生成する
-- @param name ポート名
-- @param value 初期データ
-- @param dataType データ型名
-- @param manager CSPマネージャ（nil可）
-- @return CSP入力ポート
function CSPInPort.new(name, value, dataType, manager)
	return CSPInPort.attach(InPort.new(name, value, dataType), manager)
end

-- 既存の入力ポートにCSPの選択と読み取りを追加する
-- @param port 入力ポート
-- @param manager CSPマネージャ（nil可）
-- @return 拡張した入力ポート
function CSPInPort.attach(port, manager)
	local read = port.read
	-- バッファなし接続に共通の読み取り予約を提示する
	-- @param ticket 選択全体で共有する予約
	function port:armSelection(ticket)
		for _, connector in ipairs(self._connectors) do
			if connector.armRead then connector:armRead(ticket) end
		end
	end
	-- 選択終了時に各接続から指定の予約を取り除く
	-- @param ticket 解除する予約
	function port:disarmSelection(ticket)
		for _, connector in ipairs(self._connectors) do
			if connector.disarmRead then connector:disarmRead(ticket) end
		end
	end
	-- 確定した同期通信または読み取り可能なバッファを探す
	-- @param ticket 選択全体で共有する予約
	-- @return 読み取り可能ならtrue
	function port:select(ticket)
		for index, connector in ipairs(self._connectors) do
			if connector._cspZero then
				if ticket then connector:pullReserved(ticket) end
				if ticket and ticket.bytes ~= nil and ticket.connector == connector then
					self._cspSelected = ticket
					return true
				end
			elseif index == 1 and not connector:getBuffer():empty() then
				return true
			end
		end
		return self._directNewData
	end
	-- 選択済みの読み取り予約を取り消す
	function port:releaseSelection()
		if self._cspSelected then self._cspSelected.cancelled = true end
		self._cspSelected = nil
	end
	-- 選択済みの同期通信を受け取るか、接続から新たに読み取る
	-- @return 受信値。バッファなし接続ではポートステータスも返す
	function port:read()
		local ticket = self._cspSelected
		self._cspSelected = nil
		local connector = ticket and ticket.connector or self._connectors[1]
		if not connector or not connector._cspZero then return read(self) end
		local data = {}
		local status
		if ticket and not ticket.cancelled and not connector._cspClosed then
			status = connector:readReserved(data, ticket)
		elseif ticket then
			status = DataPortStatus.CONNECTION_LOST
		else
			status = connector:read(data)
		end
		if status == DataPortStatus.PORT_OK then self._value = data._data end
		return data._data, status
	end
	-- 選択した入力ポートからデータを読み取る
	-- @return 受信値。バッファなし接続ではポートステータスも返す
	function port:readData() return self:read() end
	return CSPManager.attach(port, "In", manager)
end

return CSPInPort
