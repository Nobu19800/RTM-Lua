---------------------------------
--! @file CSPEventPort.lua
--! @brief CSPで選択できるイベント入力ポート
--! @class CSPEventPort
---------------------------------

local EventPort = require "openrtm.EventPort"
local CSPInPort = require "openrtm.CSPInPort"
local CSPEventPort = {}

-- イベントポートを作りCSPマネージャに登録する
-- @param name ポート名
-- @param value 初期データ
-- @param dataType データ型名
-- @param machine イベント投入先の状態機械
-- @param manager CSPマネージャ（nil可）
-- @return CSPイベントポート
function CSPEventPort.new(name, value, dataType, machine, manager)
	local port = CSPInPort.attach(EventPort.new(name, value, dataType, machine), manager)
	-- 選択した同期通信のデータを読み取り、イベントに変換する
	-- @return バッファなし接続では受信データとポートステータス
	function port:readData()
		local selected = self._cspSelected
		local connector = selected and selected.connector or self._connectors[1]
		if connector and connector._cspZero then
			local data, status = self:read()
			if data ~= nil then self:postData(data, connector:profile()) end
			return data, status
		end
		return self:dispatchEvents()
	end
	return port
end

return CSPEventPort
