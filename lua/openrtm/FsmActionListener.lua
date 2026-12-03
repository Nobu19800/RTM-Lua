---------------------------------
--! @file FsmActionListener.lua
--! @brief FSMアクション前後の通知種別とリスナーホルダ
--! @class FsmActionListener
---------------------------------

local ListenerHolder = require "openrtm.ListenerHolder"
local FsmActionListener = {}

local names = {"INIT", "ENTRY", "DO", "EXIT", "STATE_CHANGE"}
FsmActionListener.PreFsmActionListenerType = {PRE_FSM_ACTION_LISTENER_NUM = #names}
FsmActionListener.PostFsmActionListenerType = {POST_FSM_ACTION_LISTENER_NUM = #names}
for index, name in ipairs(names) do
	FsmActionListener.PreFsmActionListenerType["PRE_ON_" .. name] = index - 1
	FsmActionListener.PostFsmActionListenerType["POST_ON_" .. name] = index - 1
end

-- FSMアクション前後のリスナーホルダを生成する
-- @return 種別別のpreおよびpostホルダ
function FsmActionListener.new()
	local listeners = {pre = {}, post = {}}
	for index = 0, #names - 1 do
		listeners.pre[index] = ListenerHolder.new()
		listeners.post[index] = ListenerHolder.new()
	end
	return listeners
end

return FsmActionListener
