---------------------------------
--! @file MultilayerCompositeEC.lua
--! @brief RTCをグループ単位で協調実行する複合実行コンテキスト
--! @class MultilayerCompositeEC
---------------------------------

local PeriodicExecutionContext = require "openrtm.PeriodicExecutionContext"
local ExecutionContextFactory = require "openrtm.ExecutionContextBase".ExecutionContextFactory
local ECFactory = require "openrtm.ECFactory"
local Task = require "openrtm.Task"
local Timer = require "openrtm.Timer"
local oil = require "oil"
local socket = require "socket.core"

local MultilayerCompositeEC = {}

-- 指定された計測種別のサンプル保存領域を作る
-- @param properties 計測設定
-- @param kind execまたはperiod
-- @return サンプル保存領域（計測無効ならnil）
local function measurement(properties, kind)
	local mode = properties and properties:getProperty(kind .. "_time", "enable"):lower()
	local count = properties and tonumber(properties:getProperty(kind .. "_count", "100"))
	if mode == "disable" or mode == "no" then return nil end
	return {values = {}, next = 1, limit = math.max(1, math.min(100000, math.floor(count or 100)))}
end

-- 測定値を固定長の循環領域に追加する
-- @param series サンプル保存領域
-- @param value 測定値［秒］
local function sample(series, value)
	if series then
		series.values[series.next] = value
		series.next = series.next % series.limit + 1
	end
end

-- 収集済みの測定値から最小・最大・平均・標準偏差を計算する
-- @param series サンプル保存領域
-- @return 統計情報（測定値がない場合はnil）
local function statistics(series)
	if not series or #series.values == 0 then return nil end
	local min, max, sum = math.huge, -math.huge, 0
	for _, value in ipairs(series.values) do
		min, max, sum = math.min(min, value), math.max(max, value), sum + value
	end
	local mean = sum / #series.values
	local squared = 0
	for _, value in ipairs(series.values) do squared = squared + (value - mean)^2 end
	return {_min_interval = min, _max_interval = max, _mean_interval = mean,
		_std_deviation = math.sqrt(squared / #series.values), count = #series.values}
end

-- グループ単位の処理と計測を行う実行コンテキストを生成する
-- @return 多層複合実行コンテキスト
function MultilayerCompositeEC.new()
	local context = PeriodicExecutionContext.new()
	local bind, init = context.bindComponent, context.init
	context._layers = {}
	context._measurement = {}

	-- コンテキストとグループ計測の設定を初期化する
	-- @param properties 実行コンテキスト設定
	function context:init(properties)
		init(self, properties)
		self._layerProperties = properties
		self._measurement = {}
	end

	-- 所有RTCを結び付けて設定からメンバーのグループを読み込む
	-- @param rtc 所有RTC
	-- @return RTCの戻り値
	function context:bindComponent(rtc)
		local status = bind(self, rtc)
		if status ~= self._ReturnCode_t.RTC_OK then return status end
		self._layers = {}
		self._measurement = {}
		local members = rtc:getProperties():getProperty("conf.default.members")
		for layer in members:gmatch("[^|]+") do
			local names = {}
			for member in layer:gmatch("[^,]+") do
				local name = member:match("^%s*(.-)%s*$")
				if name ~= "" then names[#names + 1] = name end
			end
			if #names > 0 then self._layers[#self._layers + 1] = names end
		end
		return status
	end

	-- 指定したグループの実行時間の統計を取得する
	-- @param layer グループ番号（0始まり）
	-- @return 統計情報（未計測ならnil）
	function context:getExecStat(layer)
		local current = self._measurement[(layer or 0) + 1]
		return current and statistics(current.exec)
	end

	-- 指定したグループの開始間隔の統計を取得する
	-- @param layer グループ番号（0始まり）
	-- @return 統計情報（未計測ならnil）
	function context:getPeriodStat(layer)
		local current = self._measurement[(layer or 0) + 1]
		return current and statistics(current.period)
	end

	-- Preserve member order within a layer. Independent layers use OiL tasks.
	-- グループごとにRTCを実行し、全グループの完了後に構成を更新する
	function context:cycle()
		local manager = require("openrtm.Manager"):instance()
		local assigned, groups = {}, {}
		for index, names in ipairs(self._layers) do
			local group = {}
			for _, name in ipairs(names) do
				local rtc = manager:getComponent(name)
				local worker = rtc and self._worker:findComponent(rtc:getObjRef())
				if worker and not assigned[worker] then
					assigned[worker] = true
					group[#group + 1] = worker
				end
			end
			if #group > 0 then groups[#groups + 1] = {members = group, index = index} end
		end
		-- グループ内の全RTCを前処理・実行・後処理の順に処理する
		-- @param group 状態機械の一覧
		local function invoke(group)
			for _, worker in ipairs(group) do worker:workerPreDo() end
			for _, worker in ipairs(group) do worker:workerDo() end
			for _, worker in ipairs(group) do worker:workerPostDo() end
		end
		local unassigned = {}
		for _, worker in ipairs(self._worker._comps) do
			if not assigned[worker] then unassigned[#unassigned + 1] = worker end
		end
		invoke(unassigned)
		local remaining = #groups
		for _, task in ipairs(groups) do
			local data = self._measurement[task.index]
			if not data then
				local options = self._layerProperties and self._layerProperties:getNode(
					"ec" .. (task.index - 1) .. ".measurement")
				data = {exec = measurement(options, "exec"), period = measurement(options, "period")}
				self._measurement[task.index] = data
			end
			-- グループの処理時間と周期を記録し完了を通知する
			function task:svc()
				local started = socket.gettime()
				if data.previous then sample(data.period, started - data.previous) end
				data.previous = started
				local ok, err = oil.pcall(invoke, self.members)
				sample(data.exec, socket.gettime() - started)
				remaining = remaining - 1
				if not ok then context._rtcout:RTC_ERROR("Composite EC layer failed: %s", tostring(err)) end
			end
			Task.start(task)
		end
		while remaining > 0 do Timer.sleep(0) end
		self._worker:updateComponentList()
	end

	-- 実行中に各グループを周期的に処理する
	-- @return 停止時に0
	function context:svc()
		while self:threadRunning() do
			local start = socket.gettime()
			self:cycle()
			local delay = self._nowait and 0 or self:getPeriod():toDouble() - (socket.gettime() - start)
			Timer.sleep(math.max(delay, 0))
		end
		return 0
	end

	return context
end

-- 多層複合実行コンテキストをファクトリに登録する
function MultilayerCompositeEC.Init()
	ExecutionContextFactory:instance():addFactory("MultilayerCompositeEC",
		MultilayerCompositeEC.new, ECFactory.ECDelete)
end

return MultilayerCompositeEC
