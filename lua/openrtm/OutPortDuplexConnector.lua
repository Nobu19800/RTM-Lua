---------------------------------
--! @file OutPortDuplexConnector.lua
--! @brief プッシュとプルを選べるduplex出力コネクタ
--! @class OutPortDuplexConnector
---------------------------------

local Pull = require "openrtm.OutPortPullConnector"
local Factory = require "openrtm.InPortConsumer".InPortConsumerFactory
local DataPortStatus = require "openrtm.DataPortStatus"
local BufferStatus = require "openrtm.BufferStatus"
local CSP = require "openrtm.CSPRendezvous"
local OutPortDuplexConnector = {}

-- プル型出力コネクタにプッシュと同期通信を追加する
-- @param info コネクタ情報
-- @param provider 出力プロバイダ
-- @param listeners コネクタリスナー
-- @return duplex出力コネクタ
function OutPortDuplexConnector.new(info, provider, listeners)
	local connector = Pull.new(info, provider, listeners)
	local write, disconnect = connector.write, connector.disconnect
	CSP.configure(connector)

	-- プッシュに利用する入力側コンシューマを設定する
	-- @param consumer 入力側コンシューマ
	function connector:setConsumer(consumer)
		self._duplexConsumer = consumer
	end

	-- バッファ内または同期送信待ちのデータがあるか確認する
	-- @return 読み取り可能ならtrue
	function connector:isReadable()
		if self._cspZero then return CSP.pending(self._cspOffer) or false end
		local buffer = self:getBuffer()
		return buffer ~= nil and not buffer:empty()
	end

	-- 有効な同期送信データを一度だけ取得して送信側の待機を解く
	-- @return バッファステータスと送信バイト列
	function connector:readOffer()
		local offer = self._cspOffer
		if not CSP.pending(offer) then return BufferStatus.BUFFER_EMPTY, "" end
		self._cspOffer = nil
		offer.delivered = true
		return BufferStatus.BUFFER_OK, offer.bytes
	end

	-- 接続先が書き込み可能な場合に期限付きの送信予約を作る
	-- @return 予約できた場合true
	function connector:reserveWrite()
		if not self._duplexConsumer or self._cspSending or self._cspClosed
			or not self._duplexConsumer:isWritable(false) or self._cspClosed then return false end
		self._cspWriteReservation = {deadline = CSP.deadline(self._cspTimeout)}
		return true
	end

	-- 現在の送信予約を解除する
	function connector:releaseWrite()
		self._cspWriteReservation = nil
	end

	-- 期限内の予約を使ってデータを送る
	-- @param data 送信値とデータ型を持つテーブル
	-- @return ポートステータス
	function connector:commitWrite(data)
		if self._cspClosed then return DataPortStatus.CONNECTION_LOST end
		if not CSP.pending(self._cspWriteReservation) then
			self:releaseWrite()
			return DataPortStatus.SEND_TIMEOUT
		end
		return self:write(data)
	end

	-- 受信可能ならプッシュし、受信拒否時はプルで取得できるようにする
	-- @param data 送信値とデータ型を持つテーブル
	-- @return ポートステータス
	function connector:write(data)
		local consumer = self._duplexConsumer
		if not consumer then return DataPortStatus.PRECONDITION_NOT_MET end
		local alreadyReady = CSP.pending(self._cspWriteReservation)
		self:releaseWrite()
		if self._cspZero then
			if self._cspOffer or self._cspSending then return DataPortStatus.PRECONDITION_NOT_MET end
			self._cspSending = true
			local value = self:stampData("on_write", data._data)
			local bytes = self:transformData("serialize", self:stampData("on_send", value), data._type)
			if type(bytes) ~= "string" then
				self._cspSending = nil
				return DataPortStatus.PORT_ERROR
			end
			local offer = {deadline = CSP.deadline(self._cspTimeout), bytes = bytes}
			if (alreadyReady or consumer:isWritable(false)) and not self._cspClosed then
				local status = consumer:put(bytes)
				if status ~= DataPortStatus.SEND_FULL and status ~= DataPortStatus.BUFFER_FULL then
					self._cspSending = nil
					return status
				end
			end
			self._cspOffer = offer
			while not self._cspClosed and not offer.delivered and CSP.pending(offer) do
				CSP.wait(offer.deadline)
			end
			self._cspOffer, self._cspSending = nil, nil
			if offer.delivered then return DataPortStatus.PORT_OK end
			return self._cspClosed and DataPortStatus.CONNECTION_LOST or DataPortStatus.SEND_TIMEOUT
		end
		if self:isReadable() or not (alreadyReady or consumer:isWritable(false)) then return write(self, data) end
		local value = self:stampData("on_write", data._data)
		local bytes = self:transformData("serialize", self:stampData("on_send", value), data._type)
		if type(bytes) ~= "string" then return DataPortStatus.PORT_ERROR end
		local status = consumer:put(bytes)
		if status == DataPortStatus.SEND_FULL or status == DataPortStatus.BUFFER_FULL then
			return write(self, data)
		end
		return status
	end

	-- 送信予約とコンシューマを解除して接続を切断する
	-- @return ポートステータス
	function connector:disconnect()
		self._cspClosed = true
		self._cspOffer = nil
		self:releaseWrite()
		if self._duplexConsumer then
			Factory:instance():deleteObject(self._duplexConsumer)
			self._duplexConsumer = nil
		end
		return disconnect(self)
	end

	return connector
end

return OutPortDuplexConnector
