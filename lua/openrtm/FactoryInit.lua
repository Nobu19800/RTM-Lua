---------------------------------
--! @file FactoryInit.lua
--! @brief 各ファクトリの登録を実行する関数
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

-- 各ファクトリの登録を実行する
local FactoryInit= function()
	local InPortCorbaCdrProvider = require "openrtm.InPortCorbaCdrProvider"
	local InPortCorbaCdrConsumer = require "openrtm.InPortCorbaCdrConsumer"
	local OutPortCorbaCdrProvider = require "openrtm.OutPortCorbaCdrProvider"
	local OutPortCorbaCdrConsumer = require "openrtm.OutPortCorbaCdrConsumer"
	local InPortDSProvider = require "openrtm.InPortDSProvider"
	local InPortDSConsumer = require "openrtm.InPortDSConsumer"
	local OutPortDSProvider = require "openrtm.OutPortDSProvider"
	local OutPortDSConsumer = require "openrtm.OutPortDSConsumer"
	local InPortDirectProvider = require "openrtm.InPortDirectProvider"
	local InPortDirectConsumer = require "openrtm.InPortDirectConsumer"
	local OutPortDirectProvider = require "openrtm.OutPortDirectProvider"
	local OutPortDirectConsumer = require "openrtm.OutPortDirectConsumer"
	local NumberingPolicy = require "openrtm.NumberingPolicy"
	local ProcessUniquePolicy = NumberingPolicy.ProcessUniquePolicy
	local NamingServiceNumberingPolicy = require "openrtm.NamingServiceNumberingPolicy"
	local NodeNumberingPolicy = require "openrtm.NodeNumberingPolicy"
	local CdrRingBuffer = require "openrtm.CdrRingBuffer"
	local PublisherFlush = require "openrtm.PublisherFlush"
	local PublisherNew = require "openrtm.PublisherNew"
	local PublisherPeriodic = require "openrtm.PublisherPeriodic"
	local CORBA_CdrMemoryStream = require "openrtm.CORBA_CdrMemoryStream"
	local ComponentObserverConsumer = require "openrtm.ComponentObserverConsumer"
	local SharedMemory = require "openrtm.SharedMemory"
	local LogstreamFile = require "openrtm.LogstreamFile"

	CdrRingBuffer.Init()
	CORBA_CdrMemoryStream.Init()
	ComponentObserverConsumer.Init()
	require("openrtm.InPortCSPConsumer").Init()
	require("openrtm.InPortCSPProvider").Init()
	require("openrtm.OutPortCSPConsumer").Init()
	require("openrtm.OutPortCSPProvider").Init()
	if SharedMemory.isAvailable() then
		require("openrtm.InPortSHMConsumer").Init()
		require("openrtm.InPortSHMProvider").Init()
		require("openrtm.OutPortSHMConsumer").Init()
		require("openrtm.OutPortSHMProvider").Init()
	end

	InPortCorbaCdrConsumer.Init()
	InPortCorbaCdrProvider.Init()
	OutPortCorbaCdrConsumer.Init()
	OutPortCorbaCdrProvider.Init()
	InPortDSConsumer.Init()
	InPortDSProvider.Init()
	OutPortDSConsumer.Init()
	OutPortDSProvider.Init()
	InPortDirectConsumer.Init()
	InPortDirectProvider.Init()
	OutPortDirectConsumer.Init()
	OutPortDirectProvider.Init()
	ProcessUniquePolicy.Init()
	NamingServiceNumberingPolicy.Init()
	NodeNumberingPolicy.Init()

	PublisherFlush.Init()
	PublisherNew.Init()
	PublisherPeriodic.Init()

	LogstreamFile.Init()
end

--_G["openrtm.FactoryInit"] = FactoryInit




return FactoryInit
