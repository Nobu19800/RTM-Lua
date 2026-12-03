---------------------------------
--! @file PublisherPeriodic.lua
--! @brief 送信バッファを一定周期で処理するパブリッシャ
--! @class PublisherPeriodic
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local PublisherNew = require "openrtm.PublisherNew"
local PublisherFactory = require "openrtm.PublisherBase".PublisherFactory
local PublisherPeriodic = {}
--_G["openrtm.PublisherPeriodic"] = PublisherPeriodic

-- 周期駆動のパブリッシャを生成する
-- @return パブリッシャ
PublisherPeriodic.new = function()
	return PublisherNew.new(true)
end

PublisherPeriodic.init = PublisherPeriodic.new

-- periodicをパブリッシャファクトリに登録する
function PublisherPeriodic.Init()
	PublisherFactory:instance():addFactory("periodic", PublisherPeriodic.new, PublisherNew.Delete)
end


return PublisherPeriodic
