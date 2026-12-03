---------------------------------
--! @file InPortCorbaConsumerBase.lua
--! @brief CORBAデータポートコンシューマの接続・切断共通処理
--! @class InPortCorbaConsumerBase
---------------------------------

local CorbaConsumer = require "openrtm.CorbaConsumer"
local NVUtil = require "openrtm.NVUtil"
local RTCUtil = require "openrtm.RTCUtil"
local oil = require "oil"

local InPortCorbaConsumerBase = {}

-- 接続プロファイルから参照を取得するコンシューマを生成する
-- @param interfaceType プロファイル内の転送形式
-- @param repositoryId CORBAインターフェースのリポジトリID
-- @param direction inportまたはoutport（既定はinport）
-- @return コンシューマオブジェクト
function InPortCorbaConsumerBase.new(interfaceType, repositoryId, direction)
	local obj = CorbaConsumer.new(repositoryId)
	local prefix = "dataport." .. interfaceType .. "." .. (direction or "inport")

	-- 指定したプロファイル項目から型付きの参照を取得する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @param suffix _iorまたは_ref
	-- @return CORBA参照（無効ならnil）
	local function getReference(properties, suffix)
		local index = NVUtil.find_index(properties, prefix .. suffix)
		if index < 0 then
			return nil
		end
		local value = NVUtil.any_from_any(properties[index].value)
		if value == nil or value == oil.corba.idl.null or value == "" then
			return nil
		end
		local orb = require("openrtm.Manager"):instance():getORB()
		local ok, reference = oil.pcall(function()
			if suffix == "_ior" then
				if type(value) == "string" then
					return RTCUtil.newproxy(orb, value, repositoryId)
				end
				return nil
			end
			return orb:narrow(value, repositoryId)
		end)
		if ok and reference ~= oil.corba.idl.null then
			return reference
		end
	end

	-- 取得したCORBA参照を接続先として登録する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @param suffix _iorまたは_ref
	-- @return 登録成功時true
	local function subscribe(self, properties, suffix)
		local reference = getReference(properties, suffix)
		return reference ~= nil and self:setObject(reference)
	end

	-- 取得した参照が現在の接続先と一致する場合だけ解除する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @param suffix _iorまたは_ref
	-- @return 解除成功時true
	local function unsubscribe(self, properties, suffix)
		local reference = getReference(properties, suffix)
		local current = self:_ptr(true)
		if not reference or not current then
			return false
		end
		local ok, equivalent = oil.pcall(NVUtil._is_equivalent, current, reference,
			current.getObjRef, reference.getObjRef)
		if not ok or not equivalent then
			return false
		end
		self:releaseObject()
		return true
	end

	-- 初期化プロパティを保持する
	-- @param properties コンシューマ設定
	function obj:init(properties)
		self._properties = properties
	end

	-- コンシューマ側の公開プロファイルを変更しない
	function obj:publishInterfaceProfile()
	end

	-- IOR文字列から接続先を登録する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @return 登録成功時true
	function obj:subscribeFromIor(properties)
		return subscribe(self, properties, "_ior")
	end

	-- CORBA参照から接続先を登録する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @return 登録成功時true
	function obj:subscribeFromRef(properties)
		return subscribe(self, properties, "_ref")
	end

	-- IOR文字列が現在の接続先に対応すれば解除する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @return 解除成功時true
	function obj:unsubscribeFromIor(properties)
		return unsubscribe(self, properties, "_ior")
	end

	-- CORBA参照が現在の接続先と一致すれば解除する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @return 解除成功時true
	function obj:unsubscribeFromRef(properties)
		return unsubscribe(self, properties, "_ref")
	end

	-- IORを優先し、利用できなければCORBA参照で接続する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @return 登録成功時true
	function obj:subscribeInterface(properties)
		return self:subscribeFromIor(properties) or self:subscribeFromRef(properties)
	end

	-- IORまたはCORBA参照で現在の接続先を照合して解除する
	-- @param properties 接続プロファイルの名前・値一覧
	-- @return 解除成功時true
	function obj:unsubscribeInterface(properties)
		return self:unsubscribeFromIor(properties) or self:unsubscribeFromRef(properties)
	end

	return obj
end

return InPortCorbaConsumerBase
