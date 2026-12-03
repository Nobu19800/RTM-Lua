---------------------------------
--! @file FsmObject.lua
--! @brief 状態機械へ刺激を投入するCORBAサーバント
--! @class FsmObject
---------------------------------

local RTCUtil = require "openrtm.RTCUtil"
local FsmObject = {}
local repositoryId = "IDL:omg.org/RTC/FsmObject:1.0"

-- RTC::FsmObjectサーバントを生成する
-- @param manager RTCマネージャ
-- @param machine 刺激を受け取る状態機械
-- @param component 実行コンテキストの確認に使うRTC（nil可）
-- @return FSMサーバント
function FsmObject.new(manager, machine, component)
	local orb = manager:getORB()
	local codes = orb.types:lookup("::RTC::ReturnCode_t").labelvalue
	local obj = {}
	-- 指定した刺激を状態機械のイベントキューに投入する
	-- @param event 刺激名
	-- @param contextId 実行コンテキストID
	-- @return RTC_OKまたはBAD_PARAMETER
	function obj:send_stimulus(event, contextId)
		if type(event) ~= "string" or event == "" then
			return codes.BAD_PARAMETER
		end
		if component then
			if type(contextId) ~= "number" or contextId % 1 ~= 0 or contextId < 0 then
				return codes.BAD_PARAMETER
			end
			local context = component:get_context(contextId)
			if not context then return codes.BAD_PARAMETER end
			machine:post(event, nil, contextId)
		else
			machine:post(event)
		end
		return codes.RTC_OK
	end
	obj._servant = orb:newservant(obj, nil, repositoryId)
	obj._reference = RTCUtil.getReference(orb, obj._servant, repositoryId)
	-- FSMサービスのオブジェクトリファレンスを取得する
	-- @return オブジェクトリファレンス（終了後はnil）
	function obj:getObjRef()
		return self._reference
	end
	-- サーバントの公開を終了しリファレンスを解除する
	function obj:close()
		if self._servant then
			orb:deactivate(self._servant)
			self._servant, self._reference = nil, nil
		end
	end
	return obj
end

return FsmObject
