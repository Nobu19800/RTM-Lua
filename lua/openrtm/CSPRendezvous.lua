---------------------------------
--! @file CSPRendezvous.lua
--! @brief CSPのバッファなし通信と期限管理の共通処理
--! @class CSPRendezvous
---------------------------------

local Timer = require "openrtm.Timer"
local clock = require "socket.core".gettime
local CSP = {}

-- 接続のバッファなし設定と待ち時間を読み込む
-- @param connector 対象コネクタ
function CSP.configure(connector)
	local properties = connector:profile().properties
	connector._cspZero = tonumber(properties:getProperty("buffer.length", "8")) == 0
	local timeout = tonumber(properties:getProperty("channel_timeout", "10"))
	connector._cspTimeout = timeout and timeout >= 0 and timeout < math.huge and timeout or 10
end

-- 待ち時間から絶対期限を求める
-- @param timeout 待ち時間［秒］
-- @return 絶対期限［秒］
function CSP.deadline(timeout)
	return clock() + timeout
end

-- 予約が取り消されておらず期限内か確認する
-- @param ticket 確認する予約
-- @return 有効ならtrue（予約がnilならnil）
function CSP.pending(ticket)
	return ticket and not ticket.cancelled and clock() < ticket.deadline
end

-- 期限内で短時間だけ協調スケジューラに処理を戻す
-- @param deadline 絶対期限［秒］
-- @return 待機した場合true
function CSP.wait(deadline)
	local remaining = deadline - clock()
	if remaining <= 0 then return false end
	Timer.sleep(math.min(remaining, 0.002))
	return true
end

return CSP
