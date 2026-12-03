---------------------------------
--! @file OutPortSHMConsumer.lua
--! @brief 共有メモリから出力ポートのデータを取得するコンシューマ
--! @class OutPortSHMConsumer
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local SharedMemory = require "openrtm.SharedMemory"
local Cdr = require "openrtm.OutPortCorbaCdrConsumer"
local Factory = require "openrtm.OutPortConsumer".OutPortConsumerFactory
local NVUtil = require "openrtm.NVUtil"
local oil = require "oil"
local SHM = {}

-- 共有メモリ取得用のコンシューマを生成する
-- @return コンシューマオブジェクト
function SHM.new()
	local obj = Cdr.new(SharedMemory.repositoryId)
	local subscribe, unsubscribe = obj.subscribeInterface, obj.unsubscribeInterface
	-- 接続先にマッピング制御サーバントを登録する
	-- @param properties コネクタプロファイルの名前・値一覧
	-- @return 登録成功ならtrue
	function obj:subscribeInterface(properties)
		if not subscribe(self, properties) then return false end
		local ok = oil.pcall(function()
			if not self._memory then self._memory = SharedMemory.newServant() end
			self:getObject():setInterface(self._memory._reference)
		end)
		if not ok then
			self:exit()
			self:releaseObject()
		end
		return ok
	end
	-- 相手にデータの準備を要求して共有メモリから読み取る
	-- @param peer 出力側プロバイダ
	-- @return ポートステータスと取得したバイト列
	function obj:receiveData(peer)
		local status = peer:get()
		if NVUtil.getPortStatus(status) ~= self._PortStatus.PORT_OK then return status end
		local data = self._memory:readMemory()
		if data == nil then return self._PortStatus.PORT_ERROR end
		return status, data
	end
	-- ローカルの共有メモリ制御サーバントを終了する
	function obj:exit()
		if self._memory then
			self._memory:exit()
			self._memory = nil
		end
	end
	-- 接続を解除できた場合に共有メモリ制御サーバントも終了する
	-- @param properties コネクタプロファイルの名前・値一覧
	-- @return 解除成功ならtrue
	function obj:unsubscribeInterface(properties)
		local result = unsubscribe(self, properties)
		if result then self:exit() end
		return result
	end
	return obj
end

-- shared_memoryの出力側コンシューマをファクトリに登録する
function SHM.Init()
	Factory:instance():addFactory("shared_memory", SHM.new, function(consumer) consumer:exit() end)
end

return SHM
