---------------------------------
--! @file PublisherNew.lua
--! @brief バッファ内のデータをコルーチンで送信するパブリッシャ
--! @class PublisherNew
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local BufferStatus = require "openrtm.BufferStatus"
local DataPortStatus = require "openrtm.DataPortStatus"
local Factory = require "openrtm.PublisherBase".PublisherFactory
local ListenerType = require "openrtm.ConnectorListener".ConnectorDataListenerType
local PublisherFlush = require "openrtm.PublisherFlush"
local StringUtil = require "openrtm.StringUtil"
local Task = require "openrtm.Task"
local Timer = require "openrtm.Timer"
local oil = require "oil"

local PublisherNew = {}

local policies = {all = true, fifo = true, skip = true, new = true}

-- 即時通知または周期駆動のバッファ付きパブリッシャを生成する
-- @param periodic 周期駆動の場合true
-- @return パブリッシャ
function PublisherNew.new(periodic)
	local obj = PublisherFlush.new()
	local send = obj.write
	obj._skip = 0

	-- 送信方針とスキップ数、および周期駆動時の送信レートを検証する
	-- @param properties パブリッシャ設定
	-- @return ポートステータス
	function obj:init(properties)
		self._policy = StringUtil.normalize(properties:getProperty("publisher.push_policy", "new"))
		local skip = tonumber(properties:getProperty("publisher.skip_count", "0"))
		if not policies[self._policy] or not skip or skip < 0 or skip % 1 ~= 0 then
			return DataPortStatus.INVALID_ARGS
		end
		self._skipCount = skip
		if periodic then
			local rate = tonumber(properties:getProperty("publisher.push_rate", ""))
			if not rate or rate <= 0 or rate == math.huge then
				return DataPortStatus.INVALID_ARGS
			end
			self._period = 1 / rate
		end
		return DataPortStatus.PORT_OK
	end

	-- 送信待ちデータを格納するバッファを設定する
	-- @param buffer 送信バッファ
	-- @return PORT_OK
	function obj:setBuffer(buffer)
		self._buffer = buffer
		return DataPortStatus.PORT_OK
	end

	-- 指定した送信バッファイベントをリスナーに通知する
	-- @param event イベント種別名
	-- @param data 通知対象データ
	function obj:notify(event, data)
		self._listeners.connectorData_[ListenerType[event]]:notify(self._profile, data)
	end

	-- データを送信バッファへ書き込み、必要に応じて送信処理を起動する
	-- @param data 送信データ
	-- @param sec 書き込みタイムアウトの秒部
	-- @param usec 書き込みタイムアウトのマイクロ秒部
	-- @return ポートステータス
	function obj:write(data, sec, usec)
		if not self._active or not self._buffer or not self._consumer or not self._listeners then
			return DataPortStatus.PRECONDITION_NOT_MET
		end
		if self._retcode == DataPortStatus.CONNECTION_LOST then
			return self._retcode
		end
		local status = self._buffer:write(data, sec, (usec or 0) * 1000)
		if status == BufferStatus.BUFFER_FULL then
			self:notify("ON_BUFFER_FULL", data)
			return DataPortStatus.BUFFER_FULL
		elseif status == BufferStatus.TIMEOUT then
			self:notify("ON_BUFFER_WRITE_TIMEOUT", data)
			return DataPortStatus.BUFFER_TIMEOUT
		elseif status ~= BufferStatus.BUFFER_OK then
			return DataPortStatus.PORT_ERROR
		end
		self:notify("ON_BUFFER_WRITE", data)
		if self._active and not self._period and not self._worker then
			self:startWorker()
		end
		return DataPortStatus.PORT_OK
	end

	-- 設定された送信方針でバッファからデータを取り出して送る
	-- @param worker 現在のワーカー
	-- @return 処理を完了した場合true
	function obj:drain(worker)
		local buffer = self._buffer
		if self._policy == "new" and not buffer:empty() then
			self._pendingData = nil
			if buffer:readable() > 1 then
				buffer:advanceRptr(buffer:readable() - 1)
			end
		end
		local remaining = buffer:readable() + (self._pendingData and 1 or 0)
		while remaining > 0 and self._worker == worker do
			if not self._pendingData and buffer:empty() then
				break
			end
			if not self._pendingData and self._policy == "skip" and self._skip > 0 then
				buffer:advanceRptr()
				self._skip = self._skip - 1
			else
				local data = self._pendingData
				if not data then
					data = buffer:get()
					buffer:advanceRptr()
					self._pendingData = data
				end
				self:notify("ON_BUFFER_READ", data)
				if self._worker ~= worker then
					return false
				end
				local status = send(self, data, 0, 0)
				if self._worker ~= worker or status ~= DataPortStatus.PORT_OK then
					return false
				end
				self._pendingData = nil
				self._skip = self._skipCount
				if self._policy == "fifo" or self._policy == "new" then
					break
				end
			end
			remaining = remaining - 1
		end
		return true
	end

	-- 協調スケジューラに新しい送信ワーカーを登録する
	function obj:startWorker()
		local worker = {}
		self._worker = worker
		-- 有効な間、設定されたタイミングで送信バッファを処理する
		function worker:svc()
			-- Allow the caller to finish queuing before making remote calls.
			Timer.sleep(obj._period or 0)
			while obj._worker == self do
				local ok, drained = oil.pcall(obj.drain, obj, self)
				if not ok then
					obj._rtcout:RTC_ERROR("Publisher failed: %s", tostring(drained))
					break
				end
				if obj._worker ~= self or obj._retcode == DataPortStatus.CONNECTION_LOST then
					break
				end
				if not obj._period and (not drained or obj._buffer:empty()) then
					break
				end
				Timer.sleep(obj._period or 0)
			end
			if obj._worker == self then
				obj._worker = nil
			end
		end
		Task.start(worker)
	end

	-- パブリッシャを有効にし、必要なら送信処理を開始する
	-- @return ポートステータス
	function obj:activate()
		if self._active then
			return DataPortStatus.PRECONDITION_NOT_MET
		end
		self._active = true
		if self._period or self._pendingData or (self._buffer and not self._buffer:empty()) then
			self:startWorker()
		end
		return DataPortStatus.PORT_OK
	end

	-- ワーカーを無効化し、今後の送信を停止する
	-- @return PORT_OK
	function obj:deactivate()
		self._worker = nil
		self._active = false
		return DataPortStatus.PORT_OK
	end

	return obj
end

-- newとnonblockの名称でファクトリに登録する
function PublisherNew.Init()
	local factory = Factory:instance()
	factory:addFactory("new", PublisherNew.new, PublisherNew.Delete)
	factory:addFactory("nonblock", PublisherNew.new, PublisherNew.Delete)
end

-- 削除対象のパブリッシャを停止する
-- @param publisher 削除するパブリッシャ
function PublisherNew.Delete(publisher)
	publisher:deactivate()
end

return PublisherNew
