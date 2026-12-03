---------------------------------
--! @file OutPortCSPConsumer.lua
--! @brief CSP出力ポートから取得するCORBAコンシューマ
--! @class OutPortCSPConsumer
---------------------------------

local Base = require "openrtm.OutPortCorbaCdrConsumer"
local Provider = require "openrtm.OutPortCSPProvider"
local Factory = require "openrtm.OutPortConsumer".OutPortConsumerFactory
local Delete = require "openrtm.Factory".Delete
local oil = require "oil"
local OutPortCSPConsumer = {}

-- CSP出力ポート用のコンシューマを生成する
-- @return コンシューマオブジェクト
function OutPortCSPConsumer.new()
	local obj = Base.new(Provider.repositoryId)
	-- 接続先の出力ポートへ読み取り可能か問い合わせる
	-- @param retry 再探索の問い合わせならtrue
	-- @return 読み取り可能ならtrue
	function obj:isReadable(retry)
		local peer = self:getObject()
		if not peer then return false end
		local ok, readable = oil.pcall(function() return peer:is_readable(retry == true) end)
		return ok and readable == true
	end
	return obj
end

-- csp_channelの出力側コンシューマをファクトリに登録する
function OutPortCSPConsumer.Init()
	Factory:instance():addFactory("csp_channel", OutPortCSPConsumer.new, Delete)
end

return OutPortCSPConsumer
