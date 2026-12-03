---------------------------------
--! @file FiniteStateMachineComponent.lua
--! @brief イベントポートと状態機械を持つRTC
--! @class FiniteStateMachineComponent
---------------------------------

local RTObject = require "openrtm.RTObject"
local EventPort = require "openrtm.EventPort"
local FsmObject = require "openrtm.FsmObject"
local StaticFSM = require "openrtm.StaticFSM"
local FsmActionListener = require "openrtm.FsmActionListener"
local FiniteStateMachineComponent = {}

-- 階層状態機械を持つRTCを生成する
-- @param manager RTCマネージャ
-- @param states 状態定義
-- @param initial 初期状態名
-- @return 状態機械付きRTC
function FiniteStateMachineComponent.new(manager, states, initial)
	local rtc = RTObject.new(manager)
	local listeners = FsmActionListener.new()

	-- 状態アクション前のリスナーを登録する
	-- @param kind アクション種別
	-- @param listener 状態名を受け取る関数
	-- @return 解除用の登録情報（種別が無効ならnil）
	function rtc:addPreFsmActionListener(kind, listener)
		if not listeners.pre[kind] then return nil end
		local entry = {call = function(_, ...) listener(...) end}
		listeners.pre[kind]:addListener(entry, true)
		return entry
	end

	-- 状態アクション前のリスナーを解除する
	-- @param kind アクション種別
	-- @param listener 登録時に返された登録情報
	function rtc:removePreFsmActionListener(kind, listener)
		if listeners.pre[kind] then listeners.pre[kind]:removeListener(listener) end
	end

	-- 状態アクション後のリスナーを登録する
	-- @param kind アクション種別
	-- @param listener 状態名と戻り値を受け取る関数
	-- @return 解除用の登録情報（種別が無効ならnil）
	function rtc:addPostFsmActionListener(kind, listener)
		if not listeners.post[kind] then return nil end
		local entry = {call = function(_, ...) listener(...) end}
		listeners.post[kind]:addListener(entry, true)
		return entry
	end

	-- 状態アクション後のリスナーを解除する
	-- @param kind アクション種別
	-- @param listener 登録時に返された登録情報
	function rtc:removePostFsmActionListener(kind, listener)
		if listeners.post[kind] then listeners.post[kind]:removeListener(listener) end
	end

	-- 該当する状態アクションのリスナーに通知する
	-- @param stage preまたはpost
	-- @param action アクション名
	-- @param name 状態名
	function rtc:notifyFsmAction(stage, action, name)
		if stage == "pre" then
			local kind = FsmActionListener.PreFsmActionListenerType["PRE_ON_" .. action]
			listeners.pre[kind]:notify("call", name)
		else
			local kind = FsmActionListener.PostFsmActionListenerType["POST_ON_" .. action]
			listeners.post[kind]:notify("call", name, self._ReturnCode_t.RTC_OK)
		end
	end

	local machine = StaticFSM.new(states, initial, rtc)
	local finalize = rtc.on_finalize

	-- イベント入力ポートを生成してRTCに追加する
	-- @param name ポート名
	-- @param value 初期データ
	-- @param dataType データ型名
	-- @return 登録したポート（失敗時はnil）
	function rtc:addEventInPort(name, value, dataType)
		local port = EventPort.new(name, value, dataType, machine)
		if not self:addInPort(name, port) then return nil end
		return port
	end

	-- RTCの状態機械を取得する
	-- @return 状態機械
	function rtc:getStateMachine()
		return machine
	end

	-- 状態機械のCORBAサービスを必要に応じて生成する
	-- @return FSMサービスのオブジェクトリファレンス
	function rtc:getFsmService()
		if not self._fsmService then
			self._fsmService = FsmObject.new(manager, machine, self)
		end
		return self._fsmService:getObjRef()
	end

	-- イベント入力を取り込み、指定コンテキストの保留イベントを処理する
	-- @param contextId 実行コンテキストID
	-- @return RTC_OK
	function rtc:onExecute(contextId)
		for _, port in ipairs(self._inports) do
			if port.dispatchEvents then port:dispatchEvents() end
		end
		machine:run(contextId)
		return self._ReturnCode_t.RTC_OK
	end

	-- FSMサービスを解除してRTCの終了処理を実行する
	-- @return RTCの終了処理結果
	function rtc:on_finalize()
		if self._fsmService then
			self._fsmService:close()
			self._fsmService = nil
		end
		return finalize(self)
	end

	return rtc
end

return FiniteStateMachineComponent
