---------------------------------
--! @file InPortCSPProvider.lua
--! @brief CSP入力ポートの書き込みと準備状態を公開するCORBAサーバント
--! @class InPortCSPProvider
---------------------------------

local Base = require "openrtm.InPortCorbaCdrProvider"
local Factory = require "openrtm.InPortProvider".InPortProviderFactory
local Delete = require "openrtm.Factory".Delete
local InPortCSPProvider = {}
InPortCSPProvider.repositoryId = "IDL:openrtm.aist.go.jp/CSP/InPortCsp:1.0"

-- CSP入力ポート用のプロバイダを生成する
-- @return プロバイダオブジェクト
function InPortCSPProvider.new()
	local obj = Base.new(InPortCSPProvider.repositoryId, "csp_channel")
	-- コネクタまたはバッファが書き込みを受け付けるか確認する
	-- @param retry 再探索の問い合わせならtrue
	-- @return 書き込み可能ならtrue
	function obj:is_writable(retry)
		local connector = self._connector
		if not connector then return false end
		if connector.isWritable then return connector:isWritable(retry) end
		local buffer = connector:getBuffer()
		return buffer ~= nil and not buffer:full()
	end
	return obj
end

-- csp_channelの入力側プロバイダをファクトリに登録する
function InPortCSPProvider.Init()
	Factory:instance():addFactory("csp_channel", InPortCSPProvider.new, Delete)
end

return InPortCSPProvider
