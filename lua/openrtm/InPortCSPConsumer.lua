---------------------------------
--! @file InPortCSPConsumer.lua
--! @brief CSP入力ポートに送信するCORBAコンシューマ
--! @class InPortCSPConsumer
---------------------------------

local Base = require "openrtm.InPortCorbaCdrConsumer"
local Provider = require "openrtm.InPortCSPProvider"
local Factory = require "openrtm.InPortConsumer".InPortConsumerFactory
local Delete = require "openrtm.Factory".Delete
local oil = require "oil"
local InPortCSPConsumer = {}

-- CSP入力ポート用のコンシューマを生成する
-- @return コンシューマオブジェクト
function InPortCSPConsumer.new()
	local obj = Base.new(Provider.repositoryId)
	-- 接続先の入力ポートへ書き込み可能か問い合わせる
	-- @param retry 再探索の問い合わせならtrue
	-- @return 書き込み可能ならtrue
	function obj:isWritable(retry)
		local peer = self:getObject()
		if not peer then return false end
		local ok, writable = oil.pcall(function() return peer:is_writable(retry == true) end)
		return ok and writable == true
	end
	return obj
end

-- csp_channelの入力側コンシューマをファクトリに登録する
function InPortCSPConsumer.Init()
	Factory:instance():addFactory("csp_channel", InPortCSPConsumer.new, Delete)
end

return InPortCSPConsumer
