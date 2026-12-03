---------------------------------
--! @file LocalServiceAdmin.lua
--! @brief ローカルサービスの初期化・取得・終了を管理するクラス
--! @class LocalServiceAdmin
---------------------------------

--[[
Copyright (c) 2017 Nobuhiko Miyamoto
]]

local LocalServiceAdmin = {}
local factory = require "openrtm.LocalServiceBase".LocalServiceFactory
local oil = require "oil"

-- ローカルサービス管理オブジェクトを生成する
-- @param listeners サービス操作リスナー
-- @param logger エラー出力先
-- @return 管理オブジェクト
LocalServiceAdmin.new = function(listeners, logger)
	local obj = {_services = {}, _order = {}}

	-- 有効に設定されたサービスを生成し、初期化に失敗したサービスを破棄する
	-- @param properties サービス設定
	-- @return 対象サービスの初期化がすべて成功した場合true
	function obj:init(properties)
		local enabled = {}
		for name in properties:getProperty("enabled_services", "ALL"):gmatch("[^,]+") do
			enabled[name:match("^%s*(.-)%s*$")] = true
		end
		local names = factory:getIdentifiers()
		table.sort(names)
		local success = true
		for _, name in ipairs(names) do
			if (enabled.ALL or enabled[name]) and not self._services[name] then
				local service
				local ok, initialized = oil.pcall(function()
					listeners:preServiceRegister(name)
					service = factory:createObject(name)
					local options = properties:getNode(name)
					listeners:preServiceInit(options, service)
					if not service:init(options) then
						return false
					end
					self._services[name] = service
					table.insert(self._order, name)
					listeners:postServiceInit(options, service)
					listeners:postServiceRegister(name, service)
					return true
				end)
				if not ok or not initialized then
					if service and not self._services[name] then
						oil.pcall(service.finalize, service)
						factory:deleteObject(service)
					end
					logger:RTC_ERROR("Local service initialization failed (%s): %s", name, tostring(initialized))
					success = false
				end
			end
		end
		return success
	end

	-- 登録済みサービスを名前で取得する
	-- @param name サービス名
	-- @return サービス（未登録ならnil）
	function obj:getService(name)
		return self._services[name]
	end

	-- 指定サービスのプロファイルを取得する
	-- @param name サービス名
	-- @return プロファイル（未登録ならnil）
	function obj:getServiceProfile(name)
		local service = self:getService(name)
		return service and service:getProfile()
	end

	-- 全サービスのプロファイルを初期化順に取得する
	-- @return プロファイルの一覧
	function obj:getServiceProfiles()
		local profiles = {}
		for _, name in ipairs(self._order) do
			table.insert(profiles, self:getServiceProfile(name))
		end
		return profiles
	end

	-- 初期化の逆順にサービスを終了し、終了に失敗しても残りのサービスを処理する
	function obj:finalize()
		for index = #self._order, 1, -1 do
			local name = table.remove(self._order, index)
			local service = self._services[name]
			self._services[name] = nil
			local ok, err = oil.pcall(listeners.preServiceFinalize, listeners, name, service)
			if not ok then
				logger:RTC_ERROR("Local service listener failed (%s): %s", name, tostring(err))
			end
			ok, err = oil.pcall(service.finalize, service)
			if not ok then
				logger:RTC_ERROR("Local service finalization failed (%s): %s", name, tostring(err))
			end
			factory:deleteObject(service)
			ok, err = oil.pcall(listeners.postServiceFinalize, listeners, name, service)
			if not ok then
				logger:RTC_ERROR("Local service listener failed (%s): %s", name, tostring(err))
			end
		end
	end

	return obj
end


return LocalServiceAdmin
