---------------------------------
--! @file InPortCorbaCdrConsumer.lua
--! @brief CorbaCdrインターフェースで通信するInPortConsumer定義
--! 「corba_cdr」のインターフェース型で利用可能
--! OpenRTM.idlのPortServiceインターフェース
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local InPortCorbaCdrConsumer= {}
--_G["openrtm.InPortCorbaCdrConsumer"] = InPortCorbaCdrConsumer


local oil = require "oil"
local InPortConsumer = require "openrtm.InPortConsumer"
local InPortCorbaConsumerBase = require "openrtm.InPortCorbaConsumerBase"
local DataPortStatus = require "openrtm.DataPortStatus"
local NVUtil = require "openrtm.NVUtil"

local Factory = require "openrtm.Factory"
local InPortConsumerFactory = InPortConsumer.InPortConsumerFactory




-- CORBAの入力側CDRコンシューマを生成する
-- @param repositoryId 使用するIDLリポジトリID（省略時はInPortCdr）
-- @return コンシューマ
InPortCorbaCdrConsumer.new = function(repositoryId)
	local obj = InPortCorbaConsumerBase.new("corba_cdr", repositoryId or "IDL:OpenRTM/InPortCdr:1.0")
	local Manager = require "openrtm.Manager"
	obj._rtcout = Manager:instance():getLogbuf("InPortCorbaCdrConsumer")
    obj._properties = nil
	obj._PortStatus = Manager:instance():getORB().types:lookup("::OpenRTM::PortStatus").labelvalue

	-- 初期化時にプロパティ設定
	-- @param prop プロパティ
	function obj:init(prop)
		self._rtcout:RTC_TRACE("init()")
		self._properties = prop
    end

	-- データ送信
	-- @param data 送信データ
	-- @return リターンコード
	-- RTC_OK：putオペレーションが正常終了
	-- CONNECTION_LOST：通信失敗
	function obj:put(data)
		self._rtcout:RTC_PARANOID("put()")
		local ret = DataPortStatus.PORT_OK
		local success, exception = oil.pcall(
			function()
				local inportcdr = self:getObject()
				if inportcdr ~= oil.corba.idl.null then
					ret = NVUtil.getPortStatus(self:sendData(inportcdr, data))
					ret = self:convertReturnCode(ret)

					return
				end
				ret = DataPortStatus.CONNECTION_LOST
				return
			end)
		if not success then
			self._rtcout:RTC_ERROR(exception)
			return DataPortStatus.CONNECTION_LOST
		end
		return ret
	end

	-- プロパティにインターフェース情報追加
	-- @param properties プロパティ
	function obj:publishInterfaceProfile(properties)
    end

	-- 相手側の書き込み操作にCDRデータを渡す
	-- @param peer 入力側プロバイダ
	-- @param data 送信バイト列
	-- @return 相手側のポートステータス
	function obj:sendData(peer, data)
		return peer:put(data)
	end

	-- OpenRTM::PortStatusをデータポートステータスに変換
	function obj:convertReturnCode(ret)
		if ret == self._PortStatus.PORT_OK then
			return DataPortStatus.PORT_OK

		elseif ret == self._PortStatus.PORT_ERROR then
			return DataPortStatus.PORT_ERROR

		elseif ret == self._PortStatus.BUFFER_FULL then
			return DataPortStatus.SEND_FULL

		elseif ret == self._PortStatus.BUFFER_TIMEOUT then
			return DataPortStatus.SEND_TIMEOUT

		elseif ret == self._PortStatus.UNKNOWN_ERROR then
			return DataPortStatus.UNKNOWN_ERROR

		else
			return DataPortStatus.UNKNOWN_ERROR
		end
	end

	return obj
end

-- InPortCorbaCdrConsumer生成ファクトリ登録関数
InPortCorbaCdrConsumer.Init = function()
	InPortConsumerFactory:instance():addFactory("corba_cdr",
		InPortCorbaCdrConsumer.new,
		Factory.Delete)
end

return InPortCorbaCdrConsumer
