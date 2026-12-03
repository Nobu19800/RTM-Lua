---------------------------------
--! @file ByteDataStreamBase.lua
--! @brief データ型と転送形式に対応するシリアライザの登録
--! @class ByteDataStreamBase
---------------------------------

local ByteDataStreamBase = {}
local serializers = {}
local globalSerializers = {}

-- シリアライザ生成関数を登録または置換する
-- @param format 転送形式
-- @param factory データ型を受け取る生成関数
-- @param dataType 対象データ型（nilなら全データ型共通）
function ByteDataStreamBase.addSerializer(format, factory, dataType)
	assert(type(format) == "string" and format ~= "" and type(factory) == "function")
	if dataType == nil then
		globalSerializers[format] = factory
		return
	end
	if not serializers[dataType] then
		serializers[dataType] = {}
	end
	serializers[dataType][format] = factory
end

-- データ型固有の登録を優先してシリアライザを生成する
-- @param format 転送形式
-- @param dataType データ型
-- @return 生成したシリアライザ（未登録ならnil）
function ByteDataStreamBase.createSerializer(format, dataType)
	local typed = serializers[dataType]
	local factory = (typed and typed[format]) or globalSerializers[format]
	return factory and factory(dataType)
end

-- 利用できる共通形式とデータ型固有形式を重複なく取得する
-- @param dataType データ型
-- @return 名前順に並べた転送形式の一覧
function ByteDataStreamBase.getSerializerList(dataType)
	local formats = {}
	for format in pairs(globalSerializers) do
		formats[format] = true
	end
	for format in pairs(serializers[dataType] or {}) do
		formats[format] = true
	end
	local list = {}
	for format in pairs(formats) do
		list[#list + 1] = format
	end
	table.sort(list)
	return list
end

return ByteDataStreamBase
