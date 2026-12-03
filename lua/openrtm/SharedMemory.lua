---------------------------------
--! @file SharedMemory.lua
--! @brief Windows LuaJITで名前付き共有メモリを使う転送処理
--! @class SharedMemory
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local SharedMemory = {repositoryId = "IDL:OpenRTM/PortSharedMemory:1.0"}
local ok, ffi = pcall(require, "ffi")
if not ok or ffi.os ~= "Windows" then
	-- 共有メモリのバックエンドが利用できるか確認する
	-- @return Windows LuaJITで有効ならtrue
	function SharedMemory.isAvailable()
		return false
	end
	return SharedMemory
end

local oil = require "oil"
local RTCUtil = require "openrtm.RTCUtil"
local uuid = require "uuid"
local kernel = ffi.load("kernel32")
ffi.cdef[[
void* __stdcall CreateFileMappingA(void*, void*, unsigned long, unsigned long, unsigned long, const char*);
void* __stdcall OpenFileMappingA(unsigned long, int, const char*);
void* __stdcall MapViewOfFile(void*, unsigned long, unsigned long, unsigned long, size_t);
int __stdcall UnmapViewOfFile(const void*);
int __stdcall CloseHandle(void*);
]]

local headerSize = 8
local defaultSize = 2 * 1024 * 1024
local maxSize = 0xffffffff

-- 共有メモリのバックエンドが利用できるか確認する
-- @return Windows LuaJITで有効ならtrue
function SharedMemory.isAvailable()
	return true
end

-- OiL 0.5で共有メモリの容量を扱うために符号化処理を補う
function SharedMemory.prepareCodec()
	if oil.VERSION ~= "OiL 0.5" then return end
	-- The Windows OiL 0.5 bundle's struct library lacks the G format.
	-- Encode an aligned unsigned 64-bit integer as two native 32-bit words.
	local codec = require "oil.corba.giop.Codec"
	local base = 4294967296
	-- 64ビット符号なし整数を32ビットの2語に分けて符号化する
	-- @param value Luaで正確に表せる非負整数
	function codec.Encoder:ulonglong(value)
		assert(type(value) == "number" and value >= 0 and value < 9007199254740992 and value % 1 == 0,
			"unsigned long long outside exact Lua integer range")
		self:align(8)
		self:rawput("L", value % base, 4)
		self:rawput("L", math.floor(value / base), 4)
	end
	-- 受信データのバイト順に従って2語から符号なし整数を復号する
	-- @return 復号値
	function codec.Decoder:ulonglong()
		self:align(8)
		local cursor = self:jump(8)
		local first = self.unpack("L", self.data, nil, nil, cursor)
		local second = self.unpack("L", self.data, nil, nil, cursor + 4)
		local little = self.unpack("L", string.char(1, 0, 0, 0), nil, nil, 1) == 1
		return little and (first + second * base) or (second + first * base)
	end
end

-- 指定オブジェクトに共有メモリの操作を追加する
-- @param obj 対象オブジェクト（省略時は新規テーブル）
-- @return 共有メモリ操作を追加したオブジェクト
function SharedMemory.attach(obj)
	obj = obj or {}
	obj._memoryName = tostring(uuid())
	obj._memorySize = defaultSize
	obj._memoryLittleEndian = true

	-- 設定から初期共有メモリ容量を読み込む
	-- @param properties 転送設定
	function obj:initMemory(properties)
		local value = properties:getProperty("shem_default_size", ""):lower()
		local number, suffix = value:match("^(%d+)([km]?)$")
		local size = tonumber(number) and tonumber(number) * ({k = 1024, m = 1048576, [""] = 1})[suffix]
		if size and size >= headerSize and size <= maxSize then
			self._memorySize = size
		end
	end

	-- 共有メモリを開く相手側のインターフェースを設定する
	-- @param peer 相手側インターフェース
	function obj:setInterface(peer)
		self._memoryPeer = peer
	end

	-- 長さヘッダのバイト順を設定する
	-- @param little リトルエンディアンならtrue
	function obj:setEndian(little)
		self._memoryLittleEndian = little
	end

	-- 現在のメモリマッピングとWindowsハンドルを閉じる
	function obj:close_memory()
		if self._memoryView then
			ffi.gc(self._memoryView, nil)
			kernel.UnmapViewOfFile(self._memoryView)
			self._memoryView = nil
		end
		if self._memoryHandle then
			ffi.gc(self._memoryHandle, nil)
			kernel.CloseHandle(self._memoryHandle)
			self._memoryHandle = nil
		end
	end

	-- 指定した名前の共有メモリを作成または開いてマッピングする
	-- @param size 容量［バイト］
	-- @param name マッピング名
	-- @param create 新規作成を許す場合true
	function obj:mapMemory(size, name, create)
		size = tonumber(size)
		assert(size and size >= headerSize and size <= maxSize and size % 1 == 0, "invalid shared memory size")
		assert(type(name) == "string" and name:match("^[%w_.%-]+$"), "invalid shared memory name")
		if self._memoryView and self._memorySize == size and self._memoryName == name then return end
		self:close_memory()
		local handle
		if create then
			handle = kernel.CreateFileMappingA(ffi.cast("void*", -1), nil, 4, 0, size, name)
		else
			handle = kernel.OpenFileMappingA(6, 0, name)
		end
		assert(handle ~= nil, "cannot open shared memory mapping")
		self._memoryHandle = ffi.gc(handle, kernel.CloseHandle)
		local view = kernel.MapViewOfFile(handle, 6, 0, 0, size)
		if view == nil then
			self:close_memory()
			error("cannot map shared memory")
		end
		self._memoryView = ffi.gc(ffi.cast("uint8_t*", view), kernel.UnmapViewOfFile)
		self._memoryName, self._memorySize = name, size
	end

	-- 相手が作った共有メモリを開く
	-- @param size 容量［バイト］
	-- @param name マッピング名
	function obj:open_memory(size, name)
		self:mapMemory(size, name, false)
	end

	-- 共有メモリを作成し、相手側にマッピングを要求する
	-- @param size 容量［バイト］
	-- @param name マッピング名
	function obj:create_memory(size, name)
		self:mapMemory(size, name, true)
		if self._memoryPeer then
			local opened, err = oil.pcall(function()
				self._memoryPeer:setEndian(self._memoryLittleEndian)
				self._memoryPeer:open_memory(size, name)
			end)
			if not opened then
				self:close_memory()
				error(err)
			end
		end
	end

	-- 8バイトの長さヘッダとデータを書き込む。容量不足時は再確保する
	-- @param data 送信バイト列
	function obj:writeMemory(data)
		local size = math.max(self._memorySize, #data + headerSize)
		if not self._memoryView or size ~= self._memorySize then
			if self._memoryPeer and self._memoryView then self._memoryPeer:close_memory(false) end
			self:close_memory()
			self:create_memory(size, self._memoryName)
		end
		local length = #data
		for i = 0, headerSize - 1 do
			local offset = self._memoryLittleEndian and i or headerSize - 1 - i
			self._memoryView[offset] = length % 256
			length = math.floor(length / 256)
		end
		ffi.copy(self._memoryView + headerSize, data, #data)
	end

	-- ヘッダでデータ長を検証して読み取る
	-- @return バイト列（未マッピングまたは長さが無効ならnil）
	function obj:readMemory()
		if not self._memoryView then return nil end
		local length = 0
		for i = headerSize - 1, 0, -1 do
			local offset = self._memoryLittleEndian and i or headerSize - 1 - i
			length = length * 256 + self._memoryView[offset]
			if length > self._memorySize - headerSize then return nil end
		end
		return ffi.string(self._memoryView + headerSize, length)
	end

	-- 相手側と自分のマッピングを閉じ、相手側参照を解除する
	function obj:releaseMemory()
		if self._memoryPeer and self._memoryView then
			local peer = self._memoryPeer
			oil.pcall(function() peer:close_memory(false) end)
		end
		self:close_memory()
		self._memoryPeer = nil
	end

	return obj
end

-- 共有メモリ制御のCORBAサーバントを生成する
-- @return 共有メモリ制御サーバント
function SharedMemory.newServant()
	local obj = SharedMemory.attach()
	local orb = require("openrtm.Manager"):instance():getORB()
	obj._servant = orb:newservant(obj, nil, SharedMemory.repositoryId)
	obj._reference = RTCUtil.getReference(orb, obj._servant, SharedMemory.repositoryId)
	-- マッピングを閉じてサーバントの公開を終了する
	function obj:exit()
		self:close_memory()
		orb:deactivate(self._servant)
	end
	return obj
end

return SharedMemory
