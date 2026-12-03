---------------------------------
--! @file OutPortCorbaCdrConsumer.lua
--! @brief CorbaCdrインターフェースで通信するOutPortConsumer定義
--! 「corba_cdr」のインターフェース型で利用可能
--! OpenRTM.idlのPortServiceインターフェース
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local OutPortCorbaCdrConsumer= {}
--_G["openrtm.OutPortCorbaCdrConsumer"] = OutPortCorbaCdrConsumer

local oil = require "oil"
local OutPortConsumer = require "openrtm.OutPortConsumer"
local NVUtil = require "openrtm.NVUtil"
--local BufferStatus = require "openrtm.BufferStatus"
local DataPortStatus = require "openrtm.DataPortStatus"
local OutPortCorbaConsumerBase = require "openrtm.OutPortCorbaConsumerBase"

local Factory = require "openrtm.Factory"
local OutPortConsumerFactory = OutPortConsumer.OutPortConsumerFactory

local ConnectorListener = require "openrtm.ConnectorListener"
local ConnectorListenerType = ConnectorListener.ConnectorListenerType
local ConnectorDataListenerType = ConnectorListener.ConnectorDataListenerType

-- CORBAの出力側CDRコンシューマを生成する
-- @param repositoryId 使用するIDLリポジトリID（省略時はOutPortCdr）
-- @return コンシューマ
OutPortCorbaCdrConsumer.new = function(repositoryId)
	local obj = OutPortCorbaConsumerBase.new("corba_cdr", repositoryId or "IDL:OpenRTM/OutPortCdr:1.0")
	local Manager = require "openrtm.Manager"
	obj._PortStatus = Manager:instance():getORB().types:lookup("::OpenRTM::PortStatus").labelvalue

	obj._rtcout = Manager:instance():getLogbuf("OutPortCorbaCdrConsumer")
    obj._buffer = nil
    obj._profile = nil
    obj._listeners = nil

	-- 初期化時にプロパティ設定
	-- @param prop プロパティ
	function obj:init(prop)
		self._rtcout:RTC_TRACE("init()")
    end

    -- バッファの設定
    -- @param buffer バッファ
	function obj:setBuffer(buffer)
		self._rtcout:RTC_TRACE("setBuffer()")
		self._buffer = buffer
    end

    -- コールバック関数設定
    -- @param info プロファイル
    -- @param listeners コールバック関数
	function obj:setListener(info, listeners)
		self._rtcout:RTC_TRACE("setListener()")
		self._listeners = listeners
		self._profile = info
    end

	-- データ取得
	-- @param data data._dataにデータを格納する
	-- @return リターンコード
	-- RTC_OK：getオペレーションが正常終了
	-- CONNECTION_LOST：通信失敗
	function obj:get(data)
		self._rtcout:RTC_PARANOID("get()")

		local ret = self._PortStatus.PORT_OK
		local cdr_data = ""
		local success, exception = oil.pcall(
			function()
				local outportcdr = self:getObject()
				--print(outportcdr)

				if outportcdr ~= oil.corba.idl.null then
					ret,cdr_data = self:receiveData(outportcdr)
					ret = NVUtil.getPortStatus(ret)
					return
				end
					ret = DataPortStatus.CONNECTION_LOST
					return
				end)
		if not success then
			self._rtcout:RTC_WARN("Exception caught from OutPort.get().")
			self._rtcout:RTC_ERROR(exception)
			return DataPortStatus.CONNECTION_LOST
		end
		--print(ret, DataPortStatus.CONNECTION_LOST)
		if ret == self._PortStatus.PORT_OK then
			self._rtcout:RTC_DEBUG("get() successful")
			data._data = cdr_data
			self:onReceived(data._data)
			self:onBufferWrite(data._data)

			if self._buffer:full() then
				self._rtcout:RTC_INFO("InPort buffer is full.")
				self:onBufferFull(data._data)
				self:onReceiverFull(data._data)
			end

			self._buffer:put(data._data)
			self._buffer:advanceWptr()
			self._buffer:advanceRptr()
			return DataPortStatus.PORT_OK
		end
		return self:convertReturn(ret,data._data)
	end

	-- 相手側の取得操作からCDRデータを受け取る
	-- @param peer 出力側プロバイダ
	-- @return ポートステータスとCDRバイト列
	function obj:receiveData(peer)
		return peer:get()
	end


	-- OpenRTM::PortStatusをデータポートステータスに変換
	function obj:convertReturn(status, data)
		if status == self._PortStatus.PORT_OK then

		  return DataPortStatus.PORT_OK

		elseif status == self._PortStatus.PORT_ERROR then
			self:onSenderError()
			return DataPortStatus.PORT_ERROR

		elseif status == self._PortStatus.BUFFER_FULL then

			return DataPortStatus.BUFFER_FULL

		elseif status == self._PortStatus.BUFFER_EMPTY then
			self:onSenderEmpty()
			return DataPortStatus.BUFFER_EMPTY

		elseif status == self._PortStatus.BUFFER_TIMEOUT then
			self:onSenderTimeout()
			return DataPortStatus.BUFFER_TIMEOUT

		elseif status == self._PortStatus.UNKNOWN_ERROR then
			self:onSenderError()
			return DataPortStatus.UNKNOWN_ERROR

		else
			self:onSenderError()
			return DataPortStatus.UNKNOWN_ERROR
		end
	end

	-- バッファ書き込み時のコールバック実行
	-- @param data データ
	function obj:onBufferWrite(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connectorData_[ConnectorDataListenerType.ON_BUFFER_WRITE]:notify(self._profile, data)
		end
	end
	-- バッファフル時のコールバック実行
	-- @param data データ
	function obj:onBufferFull(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connectorData_[ConnectorDataListenerType.ON_BUFFER_FULL]:notify(self._profile, data)
		end
	end
	-- データ受信時のコールバック実行
	-- @param data データ
	function obj:onReceived(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connectorData_[ConnectorDataListenerType.ON_RECEIVED]:notify(self._profile, data)
		end
	end
	-- 受信データフルのコールバック実行
	-- @param data データ
	function obj:onReceiverFull(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connectorData_[ConnectorDataListenerType.ON_RECEIVER_FULL]:notify(self._profile, data)
		end
	end
	-- 送信データエンプティのコールバック実行
	-- @param data データ
	function obj:onSenderEmpty(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connector_[ConnectorListenerType.ON_SENDER_EMPTY]:notify(self._profile)
		end
	end
	-- 送信データ時間切れ時のコールバック実行
	-- @param data データ
	function obj:onSenderTimeout(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connector_[ConnectorListenerType.ON_SENDER_TIMEOUT]:notify(self._profile)
		end
	end
	-- 送信エラー時のコールバック実行
	-- @param data データ
	function obj:onSenderError(data)
		if self._listeners ~= nil and self._profile ~= nil then
			self._listeners.connector_[ConnectorListenerType.ON_SENDER_ERROR]:notify(self._profile)
		end
	end

	return obj
end

-- OutPortCorbaCdrConsumer生成ファクトリ登録関数
OutPortCorbaCdrConsumer.Init = function()
	OutPortConsumerFactory:instance():addFactory("corba_cdr",
		OutPortCorbaCdrConsumer.new,
		Factory.Delete)
end


return OutPortCorbaCdrConsumer
