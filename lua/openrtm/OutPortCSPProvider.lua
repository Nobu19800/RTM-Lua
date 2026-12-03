---------------------------------
--! @file OutPortCSPProvider.lua
--! @brief CSP出力ポートの取得操作と準備状態を公開するCORBAサーバント
--! @class OutPortCSPProvider
---------------------------------

local Base = require "openrtm.OutPortCorbaCdrProvider"
local Factory = require "openrtm.OutPortProvider".OutPortProviderFactory
local Delete = require "openrtm.Factory".Delete
local OutPortCSPProvider = {}
OutPortCSPProvider.repositoryId = "IDL:openrtm.aist.go.jp/CSP/OutPortCsp:1.0"

-- CSP出力ポート用のプロバイダを生成する
-- @return プロバイダオブジェクト
function OutPortCSPProvider.new()
	local obj = Base.new(OutPortCSPProvider.repositoryId, "csp_channel")
	local get = obj.get
	-- バッファ内のデータまたは同期待ちの送信データを取得する
	-- @return ポートステータスとCDRバイト列
	function obj:get()
		local connector = self._connector
		if connector and connector._cspZero then
			return self:convertReturn(connector:readOffer())
		end
		return get(self)
	end
	-- コネクタが読み取りを受け付けるか確認する
	-- @param retry 再探索の問い合わせならtrue
	-- @return 読み取り可能ならtrue
	function obj:is_readable(retry)
		local connector = self._connector
		if not connector then return false end
		if connector.isReadable then return connector:isReadable(retry) end
		local buffer = connector:getBuffer()
		return buffer ~= nil and not buffer:empty()
	end
	return obj
end

-- csp_channelの出力側プロバイダをファクトリに登録する
function OutPortCSPProvider.Init()
	Factory:instance():addFactory("csp_channel", OutPortCSPProvider.new, Delete)
end

return OutPortCSPProvider
