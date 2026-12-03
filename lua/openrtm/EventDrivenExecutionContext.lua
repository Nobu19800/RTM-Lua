---------------------------------
--! @file EventDrivenExecutionContext.lua
--! @brief 実行種別をEVENT_DRIVENに設定する実行コンテキスト
--! @class EventDrivenExecutionContext
---------------------------------

local PeriodicExecutionContext = require "openrtm.PeriodicExecutionContext"
local ExecutionContextFactory = require "openrtm.ExecutionContextBase".ExecutionContextFactory
local ECFactory = require "openrtm.ECFactory"

local EventDrivenExecutionContext = {}

-- 周期実行コンテキストを基にイベント駆動種別のコンテキストを生成する
-- @return 実行コンテキスト
function EventDrivenExecutionContext.new()
	local context = PeriodicExecutionContext.new()
	context:setKind(context._ExecutionKind.EVENT_DRIVEN)
	return context
end

-- イベント駆動実行コンテキストをファクトリに登録する
function EventDrivenExecutionContext.Init()
	ExecutionContextFactory:instance():addFactory("EventDrivenExecutionContext",
		EventDrivenExecutionContext.new, ECFactory.ECDelete)
end

return EventDrivenExecutionContext
