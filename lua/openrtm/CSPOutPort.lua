---------------------------------
--! @file CSPOutPort.lua
--! @brief CSPで選択できる出力ポート
--! @class CSPOutPort
---------------------------------

local OutPort = require "openrtm.OutPort"
local CSPManager = require "openrtm.CSPManager"
local DataPortStatus = require "openrtm.DataPortStatus"
local CSPOutPort = {}

-- CSP出力ポートを生成する
-- @param name ポート名
-- @param value 初期データ
-- @param dataType データ型名
-- @param manager CSPマネージャ（nil可）
-- @return CSP出力ポート
function CSPOutPort.new(name, value, dataType, manager)
	local port = OutPort.new(name, value, dataType)
	-- 書き込み可能な接続を探し送信を予約する
	-- @return 予約できた場合true
	function port:select()
		for _, connector in ipairs(self._connectors) do
			if connector.reserveWrite and connector:reserveWrite() then
				self._cspSelected = connector
				return true
			end
		end
		return false
	end
	-- 選択済みの送信予約を解除する
	function port:releaseSelection()
		if self._cspSelected then self._cspSelected:releaseWrite() end
		self._cspSelected = nil
	end
	-- 予約済みの接続に送信する。予約がなければ通常の送信を行う
	-- @param data 送信データ（省略時は保持値）
	-- @return 送信成否。予約を使った場合はポートステータスも返す
	function port:writeData(data)
		local connector = self._cspSelected
		self._cspSelected = nil
		if not connector then return self:write(data) end
		if data == nil then data = self._value end
		local status = connector:commitWrite({_data = data, _type = dataType})
		return status == DataPortStatus.PORT_OK, status
	end
	-- 次回送信に使うデータを保持する
	-- @param data 保持するデータ
	function port:setData(data) self._value = data end
	return CSPManager.attach(port, "Out", manager)
end

return CSPOutPort
