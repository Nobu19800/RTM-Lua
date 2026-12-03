---------------------------------
--! @file ComponentObserverConsumer.lua
--! @brief RTCの状態変更とハートビートを通知するSDOコンシューマ
--! @class ComponentObserverConsumer
---------------------------------

local Actions = require "openrtm.ComponentActionListener"
local Configuration = require "openrtm.ConfigurationListener"
local DataEvents = require "openrtm.ConnectorListener".ConnectorDataListenerType
local Connect = require "openrtm.PortConnectListener"
local Factory = require "openrtm.Factory"
local NVUtil = require "openrtm.NVUtil"
local Properties = require "openrtm.Properties"
local Service = require "openrtm.SdoServiceConsumerBase"
local Task = require "openrtm.Task"
local Timer = require "openrtm.Timer"
local oil = require "oil"
local socket = require "socket.core"

local ComponentObserverConsumer = {}
local repositoryId = "IDL:OpenRTM/ComponentObserver:1.0"

local postActions = {
	RTC_STATUS = {
		POST_ON_ACTIVATED = "ACTIVE", POST_ON_DEACTIVATED = "INACTIVE",
		POST_ON_RESET = "INACTIVE", POST_ON_ABORTING = "ERROR",
		POST_ON_FINALIZE = "FINALIZE",
	},
	EC_STATUS = {
		POST_ON_RATE_CHANGED = "RATE_CHANGED", POST_ON_STARTUP = "STARTUP",
		POST_ON_SHUTDOWN = "SHUTDOWN",
	},
}

-- Component Observerコンシューマを生成する
-- @return コンシューマオブジェクト
function ComponentObserverConsumer.new()
	local obj = Service.new()
	obj._subscriptions = {}

	-- 登録先に状態通知を送る。通信失敗はログに記録する
	-- @param kind 通知種別
	-- @param hint 変更内容
	function obj:updateStatus(kind, hint)
		if self._remote then
			local ok, err = oil.pcall(function()
				self._remote:update_status(kind, hint)
			end)
			if not ok then
				self._logger:RTC_WARN("ComponentObserver notification failed: %s", tostring(err))
			end
		end
	end

	-- 通知用リスナーを登録し、解除に必要な情報を記録する
	-- @param holder リスナーホルダ
	-- @param callback 通知を受け取る関数
	function obj:subscribe(holder, callback)
		local listener = {call = callback}
		holder:addListener(listener, true)
		self._subscriptions[#self._subscriptions + 1] = {holder, listener}
	end

	-- リスナーとハートビート予約と接続先を解除する
	function obj:clear()
		self._heartbeat = nil
		for _, subscription in ipairs(self._subscriptions) do
			subscription[1]:removeListener(subscription[2])
		end
		self._subscriptions = {}
		self._remote = nil
	end

	-- プロパティに従って監視種別とハートビートを設定する
	-- @param properties 監視設定
	function obj:configure(properties)
		local rtc = self._rtc
		local observed = {}
		for kind in properties:getProperty("observed_status", "ALL"):gmatch("[%w_]+") do
			observed[kind:upper()] = true
		end
		-- イベントを状態通知に変換するリスナーを登録する
		-- @param holders リスナーホルダ一覧
		-- @param event イベント種別
		-- @param kind 通知種別
		-- @param message メッセージ接頭辞
		-- @param filter 通知条件（nil可）
		local function watch(holders, event, kind, message, filter)
			self:subscribe(holders[event], function(_, value, ...)
				if not filter or filter(...) then
					local hint = value
					if type(value) == "table" then
						hint = value.name or (value.getName and value:getName())
					end
					self:updateStatus(kind, message .. ":" .. tostring(hint))
				end
			end)
		end
		-- RTCの戻り値が成功か判定する
		-- @param ret RTCの戻り値
		-- @return RTC_OKの場合true
		local function succeeded(ret)
			return ret == rtc._ReturnCode_t.RTC_OK
		end
		if observed.ALL or observed.COMPONENT_PROFILE then
			self:subscribe(rtc:getComponentProfileListeners(), function(_, hint)
				self:updateStatus("COMPONENT_PROFILE", hint)
			end)
		end
		for kind, events in pairs(postActions) do
			if observed.ALL or observed[kind] then
				for action, message in pairs(events) do
					watch(rtc._actionListeners.postaction_,
						Actions.PostComponentActionListenerType[action], kind, message, succeeded)
				end
			end
		end
		if observed.ALL or observed.EC_STATUS then
			local types = Actions.ExecutionContextActionListenerType
			watch(rtc._actionListeners.ecaction_, types.EC_ATTACHED, "EC_STATUS", "ATTACHED")
			watch(rtc._actionListeners.ecaction_, types.EC_DETACHED, "EC_STATUS", "DETACHED")
		end
		if observed.ALL or observed.PORT_PROFILE then
			local types = Actions.PortActionListenerType
			watch(rtc._actionListeners.portaction_, types.ADD_PORT, "PORT_PROFILE", "ADD")
			watch(rtc._actionListeners.portaction_, types.REMOVE_PORT, "PORT_PROFILE", "REMOVE")
			local returns = Connect.PortConnectRetListenerType
			-- ポートの接続・切断操作が成功したか判定する
			-- @param ret RTCの戻り値
			-- @return RTC_OKの場合true
			local function connected(_, ret)
				return succeeded(ret)
			end
			watch(rtc._portconnListeners.portconnret_, returns.ON_CONNECTED, "PORT_PROFILE", "CONNECT", connected)
			watch(rtc._portconnListeners.portconnret_, returns.ON_DISCONNECTED, "PORT_PROFILE", "DISCONNECT", connected)
			-- ポートの送受信イベントを指定の最小間隔で通知する
			-- @param ports ポート一覧
			-- @param event イベント種別
			-- @param message 通知接頭辞
			-- @param option 最小間隔の設定名
			local function watchData(ports, event, message, option)
				local interval = tonumber(properties:getProperty(option, "1")) or 1
				for _, port in ipairs(ports) do
					local hint = message .. ":" .. port:getPortProfile().name
					local last = -math.huge
					self:subscribe(port._listeners.connectorData_[event], function()
						local now = socket.gettime()
						if now - last >= interval then
							last = now
							self:updateStatus("PORT_PROFILE", hint)
						end
					end)
				end
			end
			watchData(rtc._inports, DataEvents.ON_RECEIVED, "RECEIVE:InPort",
				"port_profile.receive_event.min_interval")
			watchData(rtc._outports, DataEvents.ON_SEND, "SEND:OutPort",
				"port_profile.send_event.min_interval")
		end
		if observed.ALL or observed.CONFIGURATION then
			local listeners = rtc:getConfigService()._listeners
			local names = Configuration.ConfigurationSetNameListenerType
			local sets = Configuration.ConfigurationSetListenerType
			local params = Configuration.ConfigurationParamListenerType
			for _, message in ipairs({"UPDATE_CONFIG_SET", "REMOVE_CONFIG_SET", "ACTIVATE_CONFIG_SET"}) do
				watch(listeners.configsetname_, names["ON_" .. message], "CONFIGURATION", message)
			end
			for _, message in ipairs({"SET_CONFIG_SET", "ADD_CONFIG_SET"}) do
				watch(listeners.configset_, sets["ON_" .. message], "CONFIGURATION", message)
			end
			self:subscribe(listeners.configparam_[params.ON_UPDATE_CONFIG_PARAM], function(_, name, value)
				self:updateStatus("CONFIGURATION", "UPDATE_CONFIG_PARAM:" .. tostring(name) .. "." .. tostring(value))
			end)
		end
		local interval = tonumber(properties:getProperty("heartbeat.interval", "1"))
		if properties:getProperty("heartbeat.enable", "NO"):upper() == "YES"
			and interval and interval > 0 and interval < math.huge then
			local heartbeat = {}
			self._heartbeat = heartbeat
			-- ハートビートが有効な間だけ一定間隔で通知する
			function heartbeat:svc()
				while obj._heartbeat == self do
					Timer.sleep(interval)
					if obj._heartbeat == self then
						obj:updateStatus("HEARTBEAT", "")
					end
				end
			end
			Task.start(heartbeat)
		end
	end

	-- 監視対象RTCとサービスプロファイルを登録する
	-- @param rtc 監視対象RTC
	-- @param profile SDOサービスプロファイル
	-- @return 初期化に成功した場合true
	function obj:init(rtc, profile)
		local manager = require("openrtm.Manager"):instance()
		self._logger = manager:getLogbuf("ComponentObserverConsumer")
		self._rtc = rtc
		return self:reinit(profile)
	end

	-- 接続先が有効な場合に限り監視設定を置き換える
	-- @param profile 新しいSDOサービスプロファイル
	-- @return 更新に成功した場合true
	function obj:reinit(profile)
		local manager = require("openrtm.Manager"):instance()
		local ok, remote = oil.pcall(function()
			return manager:getORB():narrow(profile.service, repositoryId)
		end)
		if not ok or not remote or remote == oil.corba.idl.null then
			return false
		end
		local properties = Properties.new()
		NVUtil.copyToProperties(properties, profile.properties or {})
		self:clear()
		self._remote = remote
		self._profile = profile
		self:configure(properties)
		return true
	end

	-- 登録済みのサービスプロファイルを取得する
	-- @return SDOサービスプロファイル
	function obj:getProfile()
		return self._profile
	end

	-- 通知と監視対象への参照を終了する
	function obj:finalize()
		self:clear()
		self._rtc = nil
	end

	return obj
end

-- Component ObserverをSDOコンシューマファクトリに登録する
function ComponentObserverConsumer.Init()
	Service.SdoServiceConsumerFactory:instance():addFactory(repositoryId,
		ComponentObserverConsumer.new, Factory.Delete)
end

return ComponentObserverConsumer
