---------------------------------
--! @file InPortSHMProvider.lua
--! @brief 共有メモリから入力ポートへデータを取り込むプロバイダ
--! @class InPortSHMProvider
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local SharedMemory = require "openrtm.SharedMemory"
local Cdr = require "openrtm.InPortCorbaCdrProvider"
local Factory = require "openrtm.InPortProvider".InPortProviderFactory
local SHM = {}

-- 共有メモリ入力用のプロバイダを生成する
-- @return プロバイダオブジェクト
function SHM.new()
	local obj = SharedMemory.attach(Cdr.new(SharedMemory.repositoryId, "shared_memory"))
	local receive, exit = obj.put, obj.exit
	-- 共有メモリにあるデータを入力コネクタに渡す
	-- @return ポートステータス
	function obj:put()
		local data = self:readMemory()
		if data == nil then return self._PortStatus.PORT_ERROR end
		return receive(self, data)
	end
	-- 共有メモリを解放しサーバントの公開を終了する
	function obj:exit()
		self:releaseMemory()
		exit(self)
	end
	return obj
end

-- shared_memoryの入力側プロバイダをファクトリに登録する
function SHM.Init()
	Factory:instance():addFactory("shared_memory", SHM.new, function() end)
end

return SHM
