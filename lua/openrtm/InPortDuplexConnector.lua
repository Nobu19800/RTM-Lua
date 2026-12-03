---------------------------------
--! @file InPortDuplexConnector.lua
--! @brief データの受信と接続先からの取得を行うduplex入力コネクタ
--! @class InPortDuplexConnector
---------------------------------

local Push = require "openrtm.InPortPushConnector"
local Factory = require "openrtm.OutPortConsumer".OutPortConsumerFactory
local DataPortStatus = require "openrtm.DataPortStatus"
local BufferStatus = require "openrtm.BufferStatus"
local CSP = require "openrtm.CSPRendezvous"
local InPortDuplexConnector = {}

-- プッシュ型の入力コネクタにプルと同期通信を追加する
-- @param info コネクタ情報
-- @param provider 入力プロバイダ
-- @param listeners コネクタリスナー
-- @param buffer 既存の受信バッファ（省略可）
-- @return duplex入力コネクタ
function InPortDuplexConnector.new(info, provider, listeners, buffer)
	local connector = Push.new(info, provider, listeners, buffer)
	local read, write, disconnect = connector.read, connector.write, connector.disconnect
	CSP.configure(connector)

	-- バッファなし接続に新しい読み取り予約を設定する
	-- @param ticket 読み取り予約
	-- @return 受付時true
	function connector:armRead(ticket)
		if not self._cspZero or self._cspClosed or CSP.pending(self._cspReader) then return false end
		self._cspReader = ticket
		return true
	end

	-- 現在の読み取り予約と一致した場合に参照を外す
	-- @param ticket 解除する予約
	function connector:disarmRead(ticket)
		if self._cspReader == ticket then self._cspReader = nil end
	end

	-- プルに利用する出力側コンシューマにバッファとリスナーを設定する
	-- @param consumer 出力側コンシューマ
	function connector:setConsumer(consumer)
		self._duplexConsumer = consumer
		consumer:setBuffer(self:getBuffer())
		consumer:setListener(self:profile(), listeners)
	end

	-- バッファの空きまたは書き込みを受け付ける読み取り予約を確認する
	-- @return 書き込み可能ならtrue
	function connector:isWritable()
		if self._cspZero then
			local ticket = self._cspReader
			if not CSP.pending(ticket) or ticket.bytes ~= nil
				or (ticket.connector and ticket.connector ~= self) then return false end
			ticket.connector = self
			return true
		end
		local current = self:getBuffer()
		return current ~= nil and not current:full()
	end

	-- 読み取り可能な受信データがあるか確認する
	-- @param retry 再探索の問い合わせならtrue
	-- @return 読み取り可能ならtrue
	function connector:isReadable(retry)
		if self._cspZero then
			return self._cspReader ~= nil and self._cspReader.bytes ~= nil
				and self._cspReader.connector == self
		end
		local current = self:getBuffer()
		if current and not current:empty() then return true end
		return self._duplexConsumer ~= nil and self._duplexConsumer:isReadable(retry)
	end

	-- 相手が読み取り可能ならプルを試み、成功時に予約へデータを設定する
	-- @param ticket 読み取り予約
	function connector:pullReserved(ticket)
		local peer = self._duplexConsumer
		if self._cspReader ~= ticket or not CSP.pending(ticket) or ticket.connector or not peer then return end
		if not peer:isReadable(false) or ticket.connector or not CSP.pending(ticket) or self._cspClosed then return end
		ticket.connector = self
		local payload = {}
		if peer:get(payload) == DataPortStatus.PORT_OK and not self._cspClosed then
			ticket.bytes = payload._data
		end
		if ticket.bytes == nil then ticket.connector = nil end
	end

	-- 受信データをバッファへ格納するか、同期通信の予約を確定する
	-- @param bytes 受信したバイト列
	-- @return バッファステータス
	function connector:write(bytes)
		if not self._cspZero then return write(self, bytes) end
		if not self:isWritable() then return BufferStatus.BUFFER_FULL end
		self._cspReader.bytes = bytes
		return BufferStatus.BUFFER_OK
	end

	-- 確定済みの受信データを消費して復号する
	-- @param data 受信値を書き込むテーブル
	-- @param ticket 確定済みの読み取り予約
	-- @return ポートステータス
	function connector:readReserved(data, ticket)
		if ticket.bytes == nil or ticket.connector ~= self then return DataPortStatus.PRECONDITION_NOT_MET end
		local bytes = ticket.bytes
		ticket.bytes = nil
		ticket.cancelled = true
		local value = self:transformData("deserialize", bytes, self._dataType)
		if value == nil then return DataPortStatus.PORT_ERROR end
		data._data = self:stampData("on_read", self:stampData("on_received", value))
		return DataPortStatus.PORT_OK
	end

	-- 受信値を読み取る。バッファなしでは期限・切断・受信まで待機する
	-- @param data 受信値を_dataに格納するテーブル
	-- @return ポートステータス
	function connector:read(data)
		if self._cspZero then
			local ticket = {deadline = CSP.deadline(self._cspTimeout)}
			if not self:armRead(ticket) then return DataPortStatus.PRECONDITION_NOT_MET end
			while not self._cspClosed and CSP.pending(ticket) and ticket.bytes == nil do
				self:pullReserved(ticket)
				if ticket.bytes == nil then CSP.wait(ticket.deadline) end
			end
			self:disarmRead(ticket)
			if self._cspClosed then return DataPortStatus.CONNECTION_LOST end
			if ticket.bytes == nil then return DataPortStatus.BUFFER_TIMEOUT end
			return self:readReserved(data, ticket)
		end
		local current = self:getBuffer()
		if not current or not current:empty() or not self._duplexConsumer then
			return read(self, data)
		end
		local bytes = {}
		local status = self._duplexConsumer:get(bytes)
		if status ~= DataPortStatus.PORT_OK then return status end
		local value = self:transformData("deserialize", bytes._data, self._dataType)
		if value == nil then return DataPortStatus.PORT_ERROR end
		data._data = self:stampData("on_read", self:stampData("on_received", value))
		return status
	end

	-- 読み取り予約とコンシューマを解除して接続を切断する
	-- @return ポートステータス
	function connector:disconnect()
		self._cspClosed = true
		if self._cspReader and self._cspReader.connector == self then
			self._cspReader.cancelled = true
		end
		self._cspReader = nil
		if self._duplexConsumer then
			Factory:instance():deleteObject(self._duplexConsumer)
			self._duplexConsumer = nil
		end
		return disconnect(self)
	end

	return connector
end

return InPortDuplexConnector
