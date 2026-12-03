---------------------------------
--! @file OutPortSHMProvider.lua
--! @brief 出力バッファのデータを共有メモリに公開するプロバイダ
--! @class OutPortSHMProvider
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local SharedMemory = require "openrtm.SharedMemory"
local Cdr = require "openrtm.OutPortCorbaCdrProvider"
local Factory = require "openrtm.OutPortProvider".OutPortProviderFactory
local oil = require "oil"
local SHM = {}

-- 共有メモリ出力用のプロバイダを生成する
-- @return プロバイダオブジェクト
function SHM.new()
	local obj = SharedMemory.attach(Cdr.new(SharedMemory.repositoryId, "shared_memory"))
	local read, exit = obj.get, obj.exit
	-- プロパティから共有メモリの初期容量を設定する
	-- @param properties 転送設定
	function obj:init(properties)
		self:initMemory(properties)
	end
	-- 出力バッファからデータを取得して共有メモリに書き込む
	-- @return ポートステータス
	function obj:get()
		local status, data = read(self)
		if status ~= self._PortStatus.PORT_OK then return status end
		local ok = oil.pcall(self.writeMemory, self, data)
		return ok and status or self._PortStatus.PORT_ERROR
	end
	-- 共有メモリを解放しサーバントの公開を終了する
	function obj:exit()
		self:releaseMemory()
		exit(self)
	end
	return obj
end

-- shared_memoryの出力側プロバイダをファクトリに登録する
function SHM.Init()
	Factory:instance():addFactory("shared_memory", SHM.new, function() end)
end

return SHM
