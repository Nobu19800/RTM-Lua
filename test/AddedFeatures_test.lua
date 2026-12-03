---------------------------------
--! @file AddedFeatures_test.lua
--! @brief 追加機能の正常系および異常系の回帰テスト
---------------------------------

local luaunit = require "luaunit"
local Properties = require "openrtm.Properties"
local Status = require "openrtm.DataPortStatus"
local BufferStatus = require "openrtm.BufferStatus"
local Task = require "openrtm.Task"
local Timer = require "openrtm.Timer"
local Manager = require "openrtm.Manager"
local ListenerHolder = require "openrtm.ListenerHolder"
local oil = require "oil"
local logger = setmetatable({}, {__index = function() return function() end end})

TestAddedFeatures = {}

-- 設定値のテーブルからテスト用プロパティを生成する
local function props(values)
	return Properties.new({defaults_map = values or {}})
end

-- コルーチンを1回進め、処理が失敗した場合はテストを失敗させる
local function resume(thread)
	local ok, first, second, third = coroutine.resume(thread)
	luaunit.assertTrue(ok, tostring(first))
	return first, second, third
end

-- バッファ満杯・タイムアウト・接続喪失が対応するステータスになることを確認する
function TestAddedFeatures:test_publisher_buffer_errors_and_connection_loss()
	local publisher = require("openrtm.PublisherNew").new()
	local listeners = require("openrtm.ConnectorListener").ConnectorListeners.new()
	local buffer = {write = function() return BufferStatus.BUFFER_FULL end, empty = function() return true end}
	publisher:setListener({}, listeners)
	publisher:setBuffer(buffer)
	publisher:setConsumer({put = function() return Status.CONNECTION_LOST end})
	luaunit.assertEquals(publisher:init(props()), Status.PORT_OK)
	luaunit.assertEquals(publisher:activate(), Status.PORT_OK)
	luaunit.assertEquals(publisher:activate(), Status.PRECONDITION_NOT_MET)
	luaunit.assertEquals(publisher:write("full"), Status.BUFFER_FULL)
	buffer.write = function() return BufferStatus.TIMEOUT end
	luaunit.assertEquals(publisher:write("timeout"), Status.BUFFER_TIMEOUT)
	buffer.write = function() return BufferStatus.BUFFER_ERROR end
	luaunit.assertEquals(publisher:write("error"), Status.PORT_ERROR)
	luaunit.assertEquals(#self.ready, 0)
	publisher:setBuffer(require("openrtm.RingBuffer").new(8))
	luaunit.assertEquals(publisher:write("disconnect"), Status.PORT_OK)
	local worker = table.remove(self.ready, 1)
	resume(worker)
	resume(worker)
	luaunit.assertEquals(coroutine.status(worker), "dead")
	luaunit.assertEquals(publisher:write("later"), Status.CONNECTION_LOST)
	luaunit.assertEquals(require("openrtm.PublisherPeriodic").new():init(
		props({["publisher.push_rate"] = "0"})), Status.INVALID_ARGS)
end

-- 初期化を拒否したサービスが破棄され、終了処理の例外後も他のサービスを処理することを確認する
function TestAddedFeatures:test_local_service_rejection_and_finalizer_failure()
	local base = require("openrtm.LocalServiceBase")
	local factory = base.LocalServiceFactory:instance()
	local rejected, failing, healthy = "coverage.reject", "coverage.failing", "coverage.healthy"
	local events, errors = {}, {}
	for _, name in ipairs({rejected, failing, healthy}) do
		local id = name
		factory:addFactory(id, function()
			local service = base.new()
			service.init = function() return id ~= rejected end
			service.finalize = function()
				events[#events + 1] = id
				if id == failing then error("finalizer failure") end
			end
			return service
		end, function() end)
	end
	local admin = require("openrtm.LocalServiceAdmin").new(logger,
		{RTC_ERROR = function(_, _, id) errors[#errors + 1] = id end})
	local ok = admin:init(props({enabled_services = table.concat({rejected, failing, healthy}, ",")}))
	local rejectedService, count = admin:getService(rejected), #admin:getServiceProfiles()
	admin:finalize()
	for _, id in ipairs({rejected, failing, healthy}) do factory:removeFactory(id) end
	luaunit.assertFalse(ok)
	luaunit.assertNil(rejectedService)
	luaunit.assertEquals(count, 2)
	luaunit.assertEquals(events, {rejected, healthy, failing})
	luaunit.assertEquals(errors, {rejected, failing})
	luaunit.assertEquals(#admin:getServiceProfiles(), 0)
end

-- 通知の例外と無効な再初期化の後も既存のObserverへの通知が続くことを確認する
function TestAddedFeatures:test_observer_survives_notification_failure_and_failed_reinit()
	local holder = ListenerHolder.new()
	local notifications, warnings = {}, 0
	self:replace(Manager, "getLogbuf", function()
		return {RTC_WARN = function() warnings = warnings + 1 end}
	end)
	self:replace(Manager, "getORB", function()
		return {narrow = function(_, ref)
			if not ref then error("invalid reference") end
			return ref
		end}
	end)
	local peer = {update_status = function(_, kind, hint)
		if hint == "bad" then error("transport failure") end
		notifications[#notifications + 1] = kind .. ":" .. hint
	end}
	local observer = require("openrtm.ComponentObserverConsumer").new()
	luaunit.assertTrue(observer:init({getComponentProfileListeners = function() return holder end},
		{service = peer, properties = {{name = "observed_status", value = "COMPONENT_PROFILE"}}}))
	holder:notify("call", "bad")
	luaunit.assertFalse(observer:reinit({}))
	holder:notify("call", "good")
	observer:finalize()
	holder:notify("call", "removed")
	luaunit.assertEquals(warnings, 1)
	luaunit.assertEquals(notifications, {"COMPONENT_PROFILE:good"})
end

-- タイムスタンプ設定後の再符号化に失敗しても認識済みの元データを保持することを確認する
function TestAddedFeatures:test_codec_failure_preserves_original_wire_data()
	local registry = require("openrtm.ByteDataStreamBase")
	registry.addSerializer("coverage-failing-codec", function()
		return {deserialize = function() return {tm = {sec = 0, nsec = 0}} end,
			serialize = function() error("encoding failure") end}
	end, "coverage-failing-type")
	local connector = require("openrtm.ConnectorBase").new()
	local failures = 0
	connector._rtcout = {RTC_ERROR = function() failures = failures + 1 end}
	function connector:profile()
		return {properties = props({timestamp_policy = "on_send", marshaling_type = "coverage-failing-codec"})}
	end
	luaunit.assertEquals(connector:stampBytes("on_send", "original", "coverage-failing-type"), "original")
	luaunit.assertEquals(failures, 1)
end

-- 相手がプッシュを拒否した場合でも同じデータをプルで受け取れることを確認する
function TestAddedFeatures:test_duplex_retries_after_peer_refuses_a_push()
	self:replace(require("openrtm.OutPortPullConnector"), "new", function(info)
		return {profile = function() return info end, disconnect = function() return Status.PORT_OK end,
			transformData = function(_, _, data) return data end, stampData = function(_, _, data) return data end}
	end)
	local output = require("openrtm.OutPortDuplexConnector").new({
		properties = props({["buffer.length"] = "0", channel_timeout = "1"}),
	})
	local attempts = 0
	output:setConsumer({isWritable = function() return true end,
		put = function() attempts = attempts + 1; return Status.SEND_FULL end})
	luaunit.assertEquals(output:write({_data = {}}), Status.PORT_ERROR)
	luaunit.assertTrue(output:reserveWrite())
	local writer = coroutine.create(function() return output:commitWrite({_data = "retry"}) end)
	resume(writer)
	luaunit.assertEquals(attempts, 1)
	luaunit.assertTrue(output:isReadable())
	local status, data = output:readOffer()
	luaunit.assertEquals(status, BufferStatus.BUFFER_OK)
	luaunit.assertEquals(data, "retry")
	luaunit.assertEquals(resume(writer), Status.PORT_OK)
	luaunit.assertEquals(output:readOffer(), BufferStatus.BUFFER_EMPTY)
end

-- 相手が共有メモリを開けなかった場合に解放され、再試行できることを確認する
function TestAddedFeatures:test_shared_memory_rolls_back_failed_peer_mapping()
	local shm = require("openrtm.SharedMemory")
	if not shm.isAvailable() then return end
	local sender, receiver = shm.attach(), shm.attach()
	sender:setInterface({setEndian = function() end, open_memory = function() error("mapping refused") end})
	luaunit.assertError(function() sender:writeMemory("rejected") end)
	luaunit.assertNil(sender:readMemory())
	sender:setInterface(receiver)
	sender:writeMemory("retry")
	luaunit.assertEquals(receiver:readMemory(), "retry")
	sender:releaseMemory()
	luaunit.assertNil(receiver:readMemory())
end

-- 外部RTCなしでコルーチンとログを検証できるよう依存先を差し替える
function TestAddedFeatures:setUp()
	self.saved = {}
	self.ready = {}
	Manager = require "openrtm.Manager"
	if not oil.pcall then self:replace(oil, "pcall", pcall) end
	if not oil.corba then self:replace(oil, "corba", {idl = {}}) end
	self:replace(Manager, "getLogbuf", function() return logger end)
	self:replace(Task, "start", function(task)
		self.ready[#self.ready + 1] = coroutine.create(function() task:svc() end)
	end)
	self:replace(Timer, "sleep", coroutine.yield)
end

-- テスト中だけフィールドを差し替え、復元する値を記録する
function TestAddedFeatures:replace(object, key, value)
	self.saved[#self.saved + 1] = {object, key, object[key]}
	object[key] = value
end

-- テストで変更したフィールドを逆順に復元する
function TestAddedFeatures:tearDown()
	for index = #self.saved, 1, -1 do
		local entry = self.saved[index]
		entry[1][entry[2]] = entry[3]
	end
end

-- 非同期および周期送信で最新値だけが送られ、停止後にワーカーが終了することを確認する
function TestAddedFeatures:test_publishers_send_latest_and_stop()
	local listeners = require("openrtm.ConnectorListener").ConnectorListeners
	for _, module in ipairs({"PublisherNew", "PublisherPeriodic"}) do
		local publisher = require("openrtm." .. module).new()
		luaunit.assertEquals(publisher:init(props({["publisher.push_policy"] = "unknown"})), Status.INVALID_ARGS)
		luaunit.assertEquals(publisher:init(props({["publisher.push_rate"] = "20"})), Status.PORT_OK)
		local sent = {}
		publisher:setBuffer(require("openrtm.RingBuffer").new(8))
		publisher:setListener({}, listeners.new())
		publisher:setConsumer({put = function(_, value)
			sent[#sent + 1] = value
			return Status.PORT_OK
		end})
		luaunit.assertEquals(publisher:write("inactive"), Status.PRECONDITION_NOT_MET)
		luaunit.assertEquals(publisher:activate(), Status.PORT_OK)
		luaunit.assertEquals(publisher:write("old"), Status.PORT_OK)
		luaunit.assertEquals(publisher:write("new"), Status.PORT_OK)
		local worker = table.remove(self.ready, 1)
		resume(worker)
		luaunit.assertEquals(#sent, 0)
		resume(worker)
		luaunit.assertEquals(sent, {"new"})
		publisher:deactivate()
		if coroutine.status(worker) ~= "dead" then resume(worker) end
		luaunit.assertEquals(coroutine.status(worker), "dead")
	end
end

-- all、fifo、skipの送信順と送信件数を確認する
function TestAddedFeatures:test_publisher_buffer_policies()
	local PublisherNew = require "openrtm.PublisherNew"
	local listeners = require("openrtm.ConnectorListener").ConnectorListeners
	for _, case in ipairs({
		{policy = "all", expected = {"a", "b", "c"}},
		{policy = "fifo", expected = {"a", "b", "c"}},
		{policy = "skip", expected = {"a", "c"}},
	}) do
		local publisher = PublisherNew.new()
		luaunit.assertEquals(publisher:init(props({["publisher.push_policy"] = case.policy,
			["publisher.skip_count"] = "1"})), Status.PORT_OK)
		publisher:setBuffer(require("openrtm.RingBuffer").new(8))
		publisher:setListener({}, listeners.new())
		local sent = {}
		publisher:setConsumer({put = function(_, value)
			sent[#sent + 1] = value
			return Status.PORT_OK
		end})
		publisher:activate()
		for _, value in ipairs({"a", "b", "c"}) do publisher:write(value) end
		local worker = table.remove(self.ready, 1)
		for _ = 1, 8 do
			if coroutine.status(worker) == "dead" then break end
			resume(worker)
		end
		luaunit.assertEquals(coroutine.status(worker), "dead")
		luaunit.assertEquals(sent, case.expected)
		publisher:deactivate()
	end
end

-- 設定で指定したサービスだけを初期化し、終了処理が一度だけ実行されることを確認する
function TestAddedFeatures:test_local_service_configuration_and_finalize()
	local base = require("openrtm.LocalServiceBase")
	local factory = base.LocalServiceFactory:instance()
	local id, finalized = "coverage.local.service", 0
	factory:addFactory(id, function()
		local service = base.new()
		service._profile.name = id
		service.finalize = function() finalized = finalized + 1 end
		return service
	end, function() end)
	local admin = require("openrtm.LocalServiceAdmin").new(logger, logger)
	luaunit.assertTrue(admin:init(props({enabled_services = id})))
	luaunit.assertTrue(admin:init(props({enabled_services = id})))
	luaunit.assertEquals(#admin:getServiceProfiles(), 1)
	luaunit.assertEquals(admin:getServiceProfile(id).name, id)
	admin:finalize()
	admin:finalize()
	factory:removeFactory(id)
	luaunit.assertEquals(finalized, 1)
	luaunit.assertNil(admin:getService(id))
end

-- データ型固有のシリアライザとタイムスタンプ設定の適用条件を確認する
function TestAddedFeatures:test_serializer_and_timestamp_policy()
	local registry = require("openrtm.ByteDataStreamBase")
	local format, dataType = "coverage-test", "coverage-type"
	registry.addSerializer(format, function()
		return {serialize = function(_, value) return "wire:" .. value end,
			deserialize = function(_, bytes) return bytes:sub(6) end}
	end, dataType)
	local connector = require("openrtm.ConnectorBase").new()
	local properties = props({marshaling_type = format, timestamp_policy = "on_read"})
	connector.profile = function() return {properties = properties} end
	luaunit.assertEquals(connector:transformData("serialize", "value", dataType), "wire:value")
	luaunit.assertEquals(connector:transformData("deserialize", "wire:value", dataType), "value")
	luaunit.assertNil(connector:transformData("serialize", "value", "unknown"))
	local original = {tm = {sec = -1, nsec = 0}, data = 42}
	luaunit.assertTrue(rawequal(connector:stampData("on_send", original), original))
	local stamped = connector:stampData("on_read", original)
	luaunit.assertEquals(stamped.data, 42)
	luaunit.assertTrue(stamped.tm.sec > 0)
	luaunit.assertEquals(original.tm.sec, -1)
end

-- 連続トリガをまとめて非同期に処理することとEVENT_DRIVEN種別を確認する
function TestAddedFeatures:test_external_tick_defers_and_coalesces_and_event_kind()
	local ec = require("openrtm.OpenHRPExecutionContext")
	local count = 0
	self:replace(ec, "new", function()
		return {running = true, _rtcout = logger,
			tick = function() count = count + 1 end,
			isRunning = function(self) return self.running end,
			stop = function(self) self.running = false end,
			getPeriod = function() return {toDouble = function() return 0.1 end} end}
	end)
	local external = require("openrtm.ExtTrigExecutionContext").new()
	external:tick()
	external:tick()
	luaunit.assertEquals(#self.ready, 1)
	resume(self.ready[1])
	luaunit.assertEquals(count, 0)
	resume(self.ready[1])
	luaunit.assertEquals(count, 1)
	external:tick()
	external:stop()
	resume(self.ready[1])
	luaunit.assertEquals(count, 1)
	self:replace(require("openrtm.PeriodicExecutionContext"), "new", function()
		return {_ExecutionKind = {EVENT_DRIVEN = 7}, setKind = function(self, kind) self.kind = kind end}
	end)
	luaunit.assertEquals(require("openrtm.EventDrivenExecutionContext").new().kind, 7)
end

-- 多層複合ECのグループ内処理順と計測サンプル数を確認する
function TestAddedFeatures:test_multilayer_execution_order_and_measurements()
	local trace = {}
	local function worker(name)
		return {workerPreDo = function() trace[#trace + 1] = name .. ":pre" end,
			workerDo = function() trace[#trace + 1] = name .. ":do" end,
			workerPostDo = function() trace[#trace + 1] = name .. ":post" end}
	end
	local owner, member = worker("owner"), worker("member")
	self:replace(Manager, "getComponent", function()
		return {getObjRef = function() return member end}
	end)
	self:replace(require("openrtm.PeriodicExecutionContext"), "new", function()
		return {_ReturnCode_t = {RTC_OK = 0}, bindComponent = function() return 0 end, init = function() end,
			_worker = {_comps = {owner, member}, findComponent = function(_, ref) return ref end,
				updateComponentList = function() trace[#trace + 1] = "done" end}}
	end)
	local ec = require("openrtm.MultilayerCompositeEC").new()
	ec:init(props({["ec0.measurement.exec_count"] = "1"}))
	ec:bindComponent({getProperties = function() return props({["conf.default.members"] = "member | member"}) end})
	for _ = 1, 2 do
		local cycle = coroutine.create(function() ec:cycle() end)
		resume(cycle)
		resume(table.remove(self.ready, 1))
		resume(cycle)
	end
	luaunit.assertEquals(table.concat(trace, ",", 1, 7), "owner:pre,owner:do,owner:post,member:pre,member:do,member:post,done")
	luaunit.assertEquals(ec:getExecStat().count, 1)
	luaunit.assertEquals(ec:getPeriodStat().count, 1)
end

-- プロファイル変更が通知され、終了後に通知先が解除されることを確認する
function TestAddedFeatures:test_observer_reports_profile_and_releases_listener()
	local peer, notifications = {}, {}
	function peer:update_status(kind, hint) notifications[#notifications + 1] = kind .. ":" .. hint end
	self:replace(Manager, "getORB", function() return {narrow = function(_, ref) return ref end} end)
	local holder = ListenerHolder.new()
	local rtc = {getComponentProfileListeners = function() return holder end}
	local observer = require("openrtm.ComponentObserverConsumer").new()
	local profile = {service = peer, properties = {{name = "observed_status", value = "COMPONENT_PROFILE"}}}
	luaunit.assertTrue(observer:init(rtc, profile))
	luaunit.assertTrue(observer:reinit(profile))
	holder:notify("call", "instance_name")
	observer:finalize()
	holder:notify("call", "vendor")
	luaunit.assertEquals(notifications, {"COMPONENT_PROFILE:instance_name"})
end

-- 入出力双方のCORBAコンシューマで参照を登録・照合・解除できることを確認する
function TestAddedFeatures:test_corba_consumer_reference_lifecycle()
	local peer = {_is_equivalent = function(self, other) return self == other end}
	self:replace(Manager, "getORB", function() return {narrow = function(_, ref) return ref end} end)
	for _, side in ipairs({"In", "Out"}) do
		local consumer = require("openrtm." .. side .. "PortCorbaConsumerBase").new("cdr", "test")
		local values = {{name = "dataport.cdr." .. side:lower() .. "port_ref", value = peer}}
		luaunit.assertTrue(consumer:subscribeInterface(values))
		luaunit.assertTrue(rawequal(consumer:_ptr(true), peer))
		luaunit.assertTrue(consumer:unsubscribeInterface(values))
	end
end

-- 親状態のイベントハンドラと実行コンテキスト別の処理、リスナー解除を確認する
function TestAddedFeatures:test_fsm_hierarchy_callbacks_and_context()
	self:replace(require("openrtm.RTObject"), "new", function() return {_ReturnCode_t = {RTC_OK = 0}} end)
	local trace = {}
	local states = {
		parent = {events = {go = "b"}, onEntry = function() trace[#trace + 1] = "parent" end},
		a = {parent = "parent"},
		b = {parent = "parent"},
	}
	local rtc = require("openrtm.FiniteStateMachineComponent").new(nil, states, "a")
	local types = require("openrtm.FsmActionListener")
	local kind = types.PostFsmActionListenerType.POST_ON_ENTRY
	local listener = rtc:addPostFsmActionListener(kind, function(state, code) trace[#trace + 1] = state .. code end)
	local fsm = rtc:getStateMachine()
	fsm:post("go", nil, 7)
	fsm:run(6)
	luaunit.assertEquals(fsm.state, "a")
	fsm:run(7)
	rtc:removePostFsmActionListener(kind, listener)
	fsm:transition("a")
	luaunit.assertEquals(trace, {"parent", "b0"})
end

-- 接続名または設定で指定したイベント名に一致するコールバックだけを投入することを確認する
function TestAddedFeatures:test_event_port_matches_profile_and_queues_callbacks()
	local profile = {name = "connection", properties = props({fsm_event_name = "sample"})}
	self:replace(require("openrtm.InPort"), "new", function()
		return {_connectors = {{profile = function() return profile end,
			getBuffer = function() return {readable = function() return 1 end} end}},
			isNew = function() return true end, read = function() return 42 end}
	end)
	local machine = require("openrtm.StaticFSM").new({idle = {}}, "idle")
	local received = {}
	local port = require("openrtm.EventPort").new("in", 0, "test", machine)
	port:bindEvent1("sample", function(data) received[#received + 1] = data end, "test")
	port:bindEvent0("connection", function() received[#received + 1] = "event" end)
	port:bindEvent0("other", function() error("unmatched event") end)
	port:dispatchEvents()
	luaunit.assertEquals(#received, 0)
	machine:run()
	luaunit.assertEquals(received, {42, "event"})
end

-- バッファなし接続での予約競合、タイムアウト、取消および切断を確認する
function TestAddedFeatures:test_zero_buffer_rendezvous_selection_timeout_and_disconnect()
	local base = {}
	function base.new(info)
		return {profile = function() return info end, transformData = function(_, _, data) return data end,
			stampData = function(_, _, data) return data end, disconnect = function() return Status.PORT_OK end}
	end
	self:replace(require("openrtm.InPortPushConnector"), "new", base.new)
	self:replace(require("openrtm.OutPortPullConnector"), "new", base.new)
	local input = require("openrtm.InPortDuplexConnector")
	local info = {properties = props({["buffer.length"] = "0", channel_timeout = "1"})}
	local manager = require("openrtm.CSPManager").new()
	local first, second = input.new(info), input.new(info)
	local port = require("openrtm.CSPInPort")
	port.attach({_connectors = {first}}, manager)
	local secondPort = port.attach({_connectors = {second}}, manager)

	local selection = coroutine.create(function() return manager:select(1) end)
	resume(selection)
	luaunit.assertTrue(second:isWritable())
	luaunit.assertFalse(first:isWritable())
	luaunit.assertEquals(second:write("accepted"), BufferStatus.BUFFER_OK)
	local ok, _, selected = resume(selection)
	luaunit.assertTrue(ok)
	luaunit.assertTrue(rawequal(selected, secondPort))
	local payload, status = selected:readData()
	luaunit.assertEquals(payload, "accepted")
	luaunit.assertEquals(status, Status.PORT_OK)
	selection = coroutine.create(function() return manager:select(1) end)
	resume(selection)
	luaunit.assertTrue(first:isWritable())
	manager:releaseSelection()
	luaunit.assertFalse(resume(selection))
	luaunit.assertFalse(first:isWritable())

	local read = coroutine.create(function() return first:read({}) end)
	resume(read)
	first:disconnect()
	luaunit.assertEquals(resume(read), Status.CONNECTION_LOST)
	local expired = input.new({properties = props({["buffer.length"] = "0", channel_timeout = "0"})})
	luaunit.assertEquals(expired:read({}), Status.BUFFER_TIMEOUT)
	luaunit.assertEquals(expired:write("late"), BufferStatus.BUFFER_FULL)

	local output = require("openrtm.OutPortDuplexConnector").new(info)
	self:replace(require("openrtm.InPortConsumer").InPortConsumerFactory:instance(), "deleteObject", function() end)
	output:setConsumer({isWritable = function() return false end})
	local sender = coroutine.create(function() return output:write({_data = "offer", _type = "test"}) end)
	resume(sender)
	luaunit.assertTrue(output:isReadable())
	local bufferStatus, value = output:readOffer()
	luaunit.assertEquals(bufferStatus, BufferStatus.BUFFER_OK)
	luaunit.assertEquals(value, "offer")
	luaunit.assertEquals(resume(sender), Status.PORT_OK)
	luaunit.assertFalse(output:isReadable())
	sender = coroutine.create(function() return output:write({_data = "pending", _type = "test"}) end)
	resume(sender)
	output:disconnect()
	luaunit.assertEquals(resume(sender), Status.CONNECTION_LOST)

	local timeout = require("openrtm.OutPortDuplexConnector").new({
		properties = props({["buffer.length"] = "0", channel_timeout = "0"}),
	})
	timeout:setConsumer({isWritable = function() return true end})
	luaunit.assertTrue(timeout:reserveWrite())
	luaunit.assertEquals(timeout:commitWrite({_data = "expired", _type = "test"}), Status.SEND_TIMEOUT)
	timeout:setConsumer({isWritable = function() return false end})
	luaunit.assertEquals(timeout:write({_data = "expired", _type = "test"}), Status.SEND_TIMEOUT)
end

-- Windows LuaJITで共有メモリの拡張・解放とプッシュ・プルの転送を確認する
function TestAddedFeatures:test_shared_memory_backend()
	local shm = require("openrtm.SharedMemory")
	if not shm.isAvailable() then
		luaunit.assertFalse(shm.isAvailable())
		return
	end
	local producer, consumer = shm.attach(), shm.attach()
	producer:setInterface(consumer)
	producer:writeMemory("payload")
	luaunit.assertEquals(consumer:readMemory(), "payload")
	local large = string.rep("x", 3 * 1024 * 1024)
	producer:writeMemory(large)
	luaunit.assertEquals(#consumer:readMemory(), #large)
	producer:releaseMemory()
	luaunit.assertNil(consumer:readMemory())

	local portStatus = {PORT_OK = 0, PORT_ERROR = 1, BUFFER_FULL = 2, BUFFER_EMPTY = 3,
		BUFFER_TIMEOUT = 4, UNKNOWN_ERROR = 5}
	local orb = {types = {lookup = function() return {labelvalue = portStatus} end},
		newservant = function(_, object) return object end,
		tostring = function() return "IOR:shared-memory-test" end,
		narrow = function(_, reference) return reference end,
		deactivate = function() end}
	self:replace(Manager, "getORB", function() return orb end)
	local input = require("openrtm.InPortSHMProvider").new()
	local observed
	input:setConnector({write = function(_, data) observed = data; return BufferStatus.BUFFER_OK end})
	local sender = require("openrtm.InPortSHMConsumer").new()
	sender:init(props({shem_default_size = "1k"}))
	sender:setObject(input)
	luaunit.assertEquals(sender:put("push"), Status.PORT_OK)
	luaunit.assertEquals(observed, "push")
	sender:releaseMemory()
	input:exit()

	local output = require("openrtm.OutPortSHMProvider").new()
	local buffer = require("openrtm.RingBuffer").new(8)
	output:setBuffer(buffer)
	output:init(props({shem_default_size = "1k"}))
	local receiver = require("openrtm.OutPortSHMConsumer").new()
	receiver:setBuffer(require("openrtm.RingBuffer").new(8))
	local profile = {{name = "dataport.corba_cdr.outport_ref", value = output}}
	luaunit.assertTrue(receiver:subscribeInterface(profile))
	buffer:write("pull")
	local data = {}
	luaunit.assertEquals(receiver:get(data), Status.PORT_OK)
	luaunit.assertEquals(data._data, "pull")
	output:exit()
	receiver:exit()
end

-- CSPのプロバイダとコンシューマで準備状態が伝わることを確認する
function TestAddedFeatures:test_csp_servants_and_consumer_readiness()
	local orb = {
		types = {lookup = function() return {labelvalue = {PORT_OK = 0}} end},
		newservant = function(_, object) return object end,
		tostring = function() return "IOR:test" end,
	}
	self:replace(Manager, "getORB", function() return orb end)
	local input = require("openrtm.InPortCSPProvider").new()
	local output = require("openrtm.OutPortCSPProvider").new()
	luaunit.assertFalse(input:is_writable(false))
	luaunit.assertFalse(output:is_readable(false))
	input:setConnector({isWritable = function(_, retry) return retry end})
	output:setConnector({isReadable = function(_, retry) return retry end})
	local sender = require("openrtm.InPortCSPConsumer").new()
	local receiver = require("openrtm.OutPortCSPConsumer").new()
	sender:setObject(input)
	receiver:setObject(output)
	luaunit.assertFalse(sender:isWritable(false))
	luaunit.assertFalse(receiver:isReadable(false))
	luaunit.assertTrue(sender:isWritable(true))
	luaunit.assertTrue(receiver:isReadable(true))
end

-- CSPマネージャが選んだ入力が状態機械のイベントとして処理されることを確認する
function TestAddedFeatures:test_csp_machine_dispatches_selected_event()
	local manager = require("openrtm.CSPManager").new()
	local machine = require("openrtm.CSPMachine").new({
		idle = {events = {ready = "done"}}, done = {},
	}, "idle", {}, manager)
	manager:addInPort({select = function() return true end,
		readData = function() machine:post("ready") end})
	luaunit.assertTrue(machine:run_event(0))
	luaunit.assertEquals(machine.state, "done")
end

-- CSP出力の予約確定・解除とイベント入力の選択を確認する
function TestAddedFeatures:test_csp_ports_commit_and_release_selected_connections()
	local committed, released
	local connector = {
		reserveWrite = function() return true end,
		releaseWrite = function() released = true end,
		commitWrite = function(_, data) committed = data; return Status.PORT_OK end,
	}
	self:replace(require("openrtm.OutPort"), "new", function()
		return {_connectors = {connector}, _value = 12}
	end)
	local manager = require("openrtm.CSPManager").new()
	local port = require("openrtm.CSPOutPort").new("out", 12, "test", manager)
	local ok, output = manager:select(0)
	luaunit.assertTrue(ok)
	luaunit.assertTrue(rawequal(output, port))
	luaunit.assertTrue(output:writeData(42))
	luaunit.assertEquals(committed, {_data = 42, _type = "test"})
	luaunit.assertTrue(manager:select(0))
	manager:releaseSelection()
	luaunit.assertTrue(released)
	output:releaseManager()
	luaunit.assertFalse(manager:select(0))

	local profile = {name = "event", properties = props()}
	self:replace(require("openrtm.InPort"), "new", function()
		return {_connectors = {{profile = function() return profile end,
			getBuffer = function() return {readable = function() return 1 end, empty = function() return false end} end}},
			isNew = function() return true end, read = function() return 67 end}
	end)
	local machine = require("openrtm.StaticFSM").new({idle = {}}, "idle")
	local event = require("openrtm.CSPEventPort").new("event", 0, "test", machine, manager)
	local payload
	event:bindEvent1("event", function(value) payload = value end, "test")
	local selected, _, input = manager:select(0)
	luaunit.assertTrue(selected)
	input:readData()
	machine:run()
	luaunit.assertEquals(payload, 67)
end

-- FSMに対する刺激で無効な実行コンテキストを拒否し、終了時にサーバントを解除することを確認する
function TestAddedFeatures:test_fsm_object_validates_context_and_deactivates()
	local deactivated
	local orb = {
		types = {lookup = function() return {labelvalue = {RTC_OK = 0, BAD_PARAMETER = 2}} end},
		newservant = function(_, object) return object end,
		deactivate = function(_, object) deactivated = object end,
	}
	self:replace(Manager, "getORB", function() return orb end)
	local machine = require("openrtm.StaticFSM").new({idle = {events = {go = "done"}}, done = {}}, "idle")
	local rtc = {get_context = function(_, id) return id == 1 and {} or nil end}
	local servant = require("openrtm.FsmObject").new(Manager, machine, rtc)
	luaunit.assertEquals(servant:send_stimulus("go", 2), 2)
	luaunit.assertEquals(servant:send_stimulus("go", 1), 0)
	machine:run(1)
	luaunit.assertEquals(machine.state, "done")
	servant:close()
	luaunit.assertTrue(rawequal(deactivated, servant))
	luaunit.assertNil(servant:getObjRef())
end

-- 既定のCDRシリアライザがManagerの符号化・復号化を使用することを確認する
function TestAddedFeatures:test_cdr_serializer_uses_manager_codec()
	self:replace(Manager, "cdrMarshal", function(_, data, typeName) return typeName .. ":" .. data end)
	self:replace(Manager, "cdrUnmarshal", function(_, bytes, typeName) return bytes:sub(#typeName + 2) end)
	local stream = require "openrtm.CORBA_CdrMemoryStream"
	stream.Init()
	local serializer = require("openrtm.ByteDataStreamBase").createSerializer("cdr", "test")
	luaunit.assertEquals(serializer:serialize("value"), "test:value")
	luaunit.assertEquals(serializer:deserialize("test:value"), "value")
end
