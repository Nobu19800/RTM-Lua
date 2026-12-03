---------------------------------
--! @file ConnectorBase.lua
--! @brief コネクタ基底クラス
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local ConnectorBase= {}
local ByteDataStreamBase = require "openrtm.ByteDataStreamBase"
local CORBA_CdrMemoryStream = require "openrtm.CORBA_CdrMemoryStream"
local Timestamp = require "openrtm.Timestamp"
local oil = require "oil"
--_G["openrtm.ConnectorBase"] = ConnectorBase


ConnectorBase.ConnectorInfo = {}

-- コネクタ情報格納オブジェクト初期化
-- @param name_ 名前
-- @param id_ コネクタID
-- @param ports_ ポートのリスト
-- @param properties_ 設定情報
-- @return コネクタ情報格納オブジェクト
ConnectorBase.ConnectorInfo.new = function(name_, id_, ports_, properties_)
	local obj = {}
	obj.name = name_
	obj.id = id_
	obj.ports = ports_
	obj.properties = properties_
	return obj
end

-- コネクタオブジェクト初期化
-- @return コネクタオブジェクト
ConnectorBase.new = function()
	local obj = {}

	-- 転送イベントに応じてデータのタイムスタンプを更新する
	-- @param event 転送イベント名
	-- @param data 対象データ
	-- @return 適用後のデータ
	function obj:stampData(event, data)
		return Timestamp.apply(self:profile(), event, data)
	end

	-- 対象の送信データを復号して時刻を更新し、再度符号化する
	-- @param event 転送イベント名
	-- @param bytes 元のバイト列
	-- @param dataType データ型名
	-- @return 更新後のバイト列（対象外または失敗時は元のバイト列）
	function obj:stampBytes(event, bytes, dataType)
		if not dataType or self:profile().properties:getProperty("timestamp_policy", "") ~= event then
			return bytes
		end
		local data = self:transformData("deserialize", bytes, dataType)
		local stamped = self:stampData(event, data)
		if stamped == data then
			return bytes
		end
		return self:transformData("serialize", stamped, dataType) or bytes
	end

	-- 接続の転送形式に従ってデータを変換する
	-- @param operation serializeまたはdeserialize
	-- @param data 変換前の値
	-- @param dataType データ型名
	-- @return 変換結果（未対応形式または変換失敗時はnil）
	function obj:transformData(operation, data, dataType)
		local format = self:profile().properties:getProperty("marshaling_type", "cdr")
		local ok, result = oil.pcall(function()
			if self._serializerType ~= dataType or self._serializerFormat ~= format or not self._serializer then
				local serializer = ByteDataStreamBase.createSerializer(format, dataType)
				if not serializer and format == "cdr" then
					serializer = CORBA_CdrMemoryStream.new(dataType)
				end
				self._serializer = serializer
				self._serializerType = dataType
				self._serializerFormat = format
			end
			if self._serializer then
				return self._serializer[operation](self._serializer, data)
			end
		end)
		if not ok then
			self._rtcout:RTC_ERROR("Serialization failed (%s): %s", format, tostring(result))
			return nil
		end
		return result
	end
	-- コネクタプロファイル取得
	-- @return コネクタプロファイル
	function obj:profile()
	end
	-- コネクタID取得
	-- @return コネクタID
	function obj:id()
	end
	-- コネクタ名
	-- @return コネクタ名
	function obj:name()
	end
	-- コネクタ切断
	-- @return リターンコード
	function obj:disconnect()
	end
	-- バッファオブジェクト所得
	-- @return バッファオブジェクト
	function obj:getBuffer()
	end
	-- 	アクティブ化
	function obj:activate()
	end
	-- 	非アクティブ化
	function obj:deactivate()
	end
	return obj
end


return ConnectorBase
