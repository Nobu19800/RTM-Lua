---------------------------------
--! @file Timestamp.lua
--! @brief ポリシーが指定された転送段階で時刻を設定する処理
--! @class Timestamp
---------------------------------

local socket = require "socket.core"
local Timestamp = {}

-- ポリシーが一致するとき時刻を書き換えたデータのコピーを返す
-- @param profile コネクタ情報
-- @param event 転送イベント名
-- @param data 対象データ
-- @return 時刻設定後の値（対象外の場合は元の値）
function Timestamp.apply(profile, event, data)
	if profile.properties:getProperty("timestamp_policy", "") ~= event
		or type(data) ~= "table" or type(data.tm) ~= "table" then
		return data
	end
	local result = {}
	for key, value in pairs(data) do
		result[key] = value
	end
	local now = socket.gettime()
	local seconds = math.floor(now)
	result.tm = {sec = seconds, nsec = math.floor((now - seconds) * 1000000) * 1000}
	return result
end

return Timestamp
