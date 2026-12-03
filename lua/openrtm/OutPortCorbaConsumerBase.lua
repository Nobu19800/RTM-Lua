---------------------------------
--! @file OutPortCorbaConsumerBase.lua
--! @brief CORBA出力ポートコンシューマの基底クラス
--! @class OutPortCorbaConsumerBase
---------------------------------

local InPortCorbaConsumerBase = require "openrtm.InPortCorbaConsumerBase"
local OutPortCorbaConsumerBase = {}

-- 出力ポートのプロファイルキーを設定したコンシューマを生成する
-- @param interfaceType プロファイル内の転送形式
-- @param repositoryId CORBAインターフェースのリポジトリID
-- @return コンシューマオブジェクト
function OutPortCorbaConsumerBase.new(interfaceType, repositoryId)
	return InPortCorbaConsumerBase.new(interfaceType, repositoryId, "outport")
end

return OutPortCorbaConsumerBase
