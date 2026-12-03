---------------------------------
--! @file ExtTrigExecutionContext.lua
--! @brief 外部トリガをコルーチンで非同期に処理する実行コンテキスト
--! @class ExtTrigExecutionContext
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local OpenHRPExecutionContext = require "openrtm.OpenHRPExecutionContext"
local ExecutionContextFactory = require "openrtm.ExecutionContextBase".ExecutionContextFactory
local ECFactory = require "openrtm.ECFactory"
local Task = require "openrtm.Task"
local Timer = require "openrtm.Timer"
local oil = require "oil"
local ExtTrigExecutionContext = {}
--_G["openrtm.ExtTrigExecutionContext"] = ExtTrigExecutionContext

-- 非同期外部トリガ用の実行コンテキストを生成する
-- @return 実行コンテキスト
ExtTrigExecutionContext.new = function()
	local obj = OpenHRPExecutionContext.new()
	local tick = obj.tick
	local stop = obj.stop

	-- 実行中ならトリガを予約し、すでに待機中のトリガとまとめる
	function obj:tick()
		if not self:isRunning() then
			return
		end
		self._pendingTick = true
		if self._tickWorker then
			return
		end
		local worker = {}
		self._tickWorker = worker
		-- 予約されたトリガを実行し、次の実行まで実行周期に従って待機する
		function worker:svc()
			Timer.sleep(0)
			while obj._tickWorker == self and obj._pendingTick and obj:isRunning() do
				obj._pendingTick = false
				local ok, err = oil.pcall(tick, obj)
				if not ok then
					obj._rtcout:RTC_ERROR("External tick failed: %s", tostring(err))
					break
				end
				Timer.sleep(obj:getPeriod():toDouble())
			end
			if obj._tickWorker == self then
				obj._tickWorker = nil
			end
		end
		Task.start(worker)
	end

	-- 処理待ちのトリガを取り消してコンテキストを停止する
	-- @return RTCの戻り値
	function obj:stop()
		self._pendingTick = false
		return stop(self)
	end

	return obj
end

-- 非同期外部トリガ実行コンテキストをファクトリに登録する
function ExtTrigExecutionContext.Init()
	ExecutionContextFactory:instance():addFactory("ExtTrigExecutionContext",
		ExtTrigExecutionContext.new, ECFactory.ECDelete)
end

return ExtTrigExecutionContext
