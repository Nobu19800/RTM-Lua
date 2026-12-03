---------------------------------
--! @file InPortSHMConsumer.lua
--! @brief 共有メモリで入力ポートに送信するコンシューマ
--! @class InPortSHMConsumer
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local SharedMemory = require "openrtm.SharedMemory"
local Cdr = require "openrtm.InPortCorbaCdrConsumer"
local Factory = require "openrtm.InPortConsumer".InPortConsumerFactory
local SHM = {}

-- 共有メモリ送信用コンシューマを生成する
-- @return コンシューマオブジェクト
function SHM.new()
	local obj = SharedMemory.attach(Cdr.new(SharedMemory.repositoryId))
	local init = obj.init
	-- プロパティから共有メモリの初期容量を設定する
	-- @param properties 転送設定
	function obj:init(properties)
		init(self, properties)
		self:initMemory(properties)
	end
	-- 共有メモリに書き込み、相手にデータ到着を通知する
	-- @param peer 入力側プロバイダ
	-- @param data 送信バイト列
	-- @return 相手側のポートステータス
	function obj:sendData(peer, data)
		self:setInterface(peer)
		self:writeMemory(data)
		return peer:put()
	end
	local unsubscribe = obj.unsubscribeInterface
	-- 共有メモリを解放して接続先の参照を解除する
	-- @param properties コネクタプロファイルの名前・値一覧
	-- @return 解除成功ならtrue
	function obj:unsubscribeInterface(properties)
		self:releaseMemory()
		return unsubscribe(self, properties)
	end
	return obj
end

-- shared_memoryの入力側コンシューマをファクトリに登録する
function SHM.Init()
	Factory:instance():addFactory("shared_memory", SHM.new, function(consumer)
		consumer:releaseMemory()
	end)
end

return SHM
