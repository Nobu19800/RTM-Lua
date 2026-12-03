---------------------------------
--! @file EventPort.lua
--! @brief 受信データを状態機械のイベントに変換する入力ポート
--! @class EventPort
---------------------------------

local InPort = require "openrtm.InPort"
local EventPort = {}

-- 状態機械にイベントを送る入力ポートを生成する
-- @param name ポート名
-- @param value 初期データ
-- @param dataType データ型名
-- @param machine イベント投入先の状態機械
-- @return イベント入力ポート
function EventPort.new(name, value, dataType, machine)
	local port = InPort.new(name, value, dataType)
	local bindings = {}

	-- 受信データを名前付きの状態機械イベントに関連付ける
	-- @param event イベント名
	-- @param selectData データの採否と値を返す関数（省略時はそのまま投入）
	function port:bindEvent(event, selectData)
		bindings[#bindings + 1] = {event = event, selectData = selectData}
	end

	-- 一致した接続から引数なしのコールバックを登録する
	-- @param event 接続名またはfsm_event_name
	-- @param callback 呼び出す関数
	function port:bindEvent0(event, callback)
		bindings[#bindings + 1] = {event = event, callback = function() callback() end}
	end

	-- 一致した接続から受信値を渡すコールバックを登録する
	-- @param event 接続名またはfsm_event_name
	-- @param callback 受信値を受け取る関数
	-- @param eventDataType ポートと同じデータ型名（省略可）
	function port:bindEvent1(event, callback, eventDataType)
		assert(eventDataType == nil or eventDataType == dataType, "event data type differs from port data type")
		bindings[#bindings + 1] = {event = event, callback = callback}
	end

	-- 受信値に一致したイベントを状態機械に投入する
	-- @param data 受信値
	-- @param profile コネクタプロファイル（nil可）
	function port:postData(data, profile)
		for _, binding in ipairs(bindings) do
			if binding.callback then
				if profile and (profile.name == binding.event
					or profile.properties:getProperty("fsm_event_name") == binding.event) then
					machine:postCallback(binding.callback, data)
				end
			elseif binding.selectData then
				local accepted, payload = binding.selectData(data)
				if accepted then machine:post(binding.event, payload) end
			else
				machine:post(binding.event, data)
			end
		end
	end

	-- 呼び出し時点で受信可能なデータをイベントとして投入する
	function port:dispatchEvents()
		-- Take a bounded snapshot so a busy producer cannot starve the EC.
		local pending = self._directNewData and 1 or 0
		local connector = self._connectors[1]
		local profile = connector and connector:profile()
		local buffer = connector and connector:getBuffer()
		if buffer then
			pending = pending + buffer:readable()
		end
		if pending == 0 and connector and connector.isReadable and connector:isReadable(false) then
			pending = 1
		end
		for _ = 1, pending do
			if not self:isNew() then break end
			local data = self:read()
			self:postData(data, profile)
		end
	end

	return port
end

return EventPort
