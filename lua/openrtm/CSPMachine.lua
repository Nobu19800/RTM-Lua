---------------------------------
--! @file CSPMachine.lua
--! @brief CSPポートの選択とイベント処理を行う状態機械
--! @class CSPMachine
---------------------------------

local StaticFSM = require "openrtm.StaticFSM"
local CSPMachine = {}

-- CSP連携用の状態機械を生成する
-- @param states 状態定義
-- @param initial 初期状態名
-- @param component 対応するRTC
-- @param manager CSPマネージャ
-- @return 状態機械
function CSPMachine.new(states, initial, component, manager)
	local machine = StaticFSM.new(states, initial, component)
	-- 状態機械が所属するRTCを取得する
	-- @return RTC
	function machine:getComp() return self.context end
	-- ポートを選択し、入力イベントと保留イベントを処理する
	-- @param timeout 選択の待ち時間［秒］
	-- @return ポートを選択できた場合true
	function machine:run_event(timeout)
		local selected, _, input = manager:select(timeout)
		if selected and input then input:readData() end
		self:run()
		return selected
	end
	return machine
end

return CSPMachine
