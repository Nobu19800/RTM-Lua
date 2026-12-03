---------------------------------
--! @file LocalServiceBase.lua
--! @brief ローカルサービスの基底クラスと生成ファクトリ
--! @class LocalServiceBase
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local LocalServiceBase= {}
local GlobalFactory = require "openrtm.GlobalFactory"
local Properties = require "openrtm.Properties"

LocalServiceBase.LocalServiceFactory = GlobalFactory.Factory.new()

-- 共有ローカルサービスファクトリを取得する
-- @return ファクトリ
function LocalServiceBase.LocalServiceFactory:instance()
	return self
end

-- 既定のプロファイルを持つローカルサービスを生成する
-- @return サービスオブジェクト
LocalServiceBase.new = function()
	local obj = {_profile = {name = "", uuid = "", properties = Properties.new()}}
	obj._profile.service = obj

	-- 初期設定をプロファイルに反映する
	-- @param properties サービス設定
	-- @return 初期化成功時true
	function obj:init(properties)
		return self:reinit(properties)
	end

	-- サービスプロファイルの設定を差し替える
	-- @param properties 新しいサービス設定
	-- @return 更新成功時true
	function obj:reinit(properties)
		self._profile.properties = properties
		return true
	end

	-- サービスプロファイルを取得する
	-- @return サービスプロファイル
	function obj:getProfile()
		return self._profile
	end

	-- サービス終了時の処理。派生サービスで必要に応じて実装する
	function obj:finalize()
	end

	return obj
end


return LocalServiceBase
