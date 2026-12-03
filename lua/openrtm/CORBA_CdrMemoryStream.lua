---------------------------------
--! @file CORBA_CdrMemoryStream.lua
--! @brief ManagerのCDR符号化・復号化を利用するシリアライザ
--! @class CORBA_CdrMemoryStream
---------------------------------

local ByteDataStreamBase = require "openrtm.ByteDataStreamBase"
local CORBA_CdrMemoryStream = {}

-- 指定したデータ型用のCDRシリアライザを生成する
-- @param dataType CORBAのデータ型名
-- @return 符号化・復号化を行うシリアライザ
function CORBA_CdrMemoryStream.new(dataType)
	local manager = require("openrtm.Manager"):instance()
	return {
		-- Luaの値をCDRバイト列に符号化する
		-- @param data 符号化する値
		-- @return CDRバイト列
		serialize = function(_, data)
			return manager:cdrMarshal(data, dataType)
		end,
		-- CDRバイト列をLuaの値に復号する
		-- @param bytes CDRバイト列
		-- @return 復号した値
		deserialize = function(_, bytes)
			return manager:cdrUnmarshal(bytes, dataType)
		end,
	}
end

-- 共通の転送形式cdrをシリアライザ一覧に登録する
function CORBA_CdrMemoryStream.Init()
	ByteDataStreamBase.addSerializer("cdr", CORBA_CdrMemoryStream.new)
end

return CORBA_CdrMemoryStream
