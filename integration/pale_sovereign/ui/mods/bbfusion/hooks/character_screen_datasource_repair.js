(function(){
    "use strict";
    if (typeof CharacterScreenDatasource === "undefined" || !CharacterScreenDatasource.prototype)
        return;

    CharacterScreenDatasource.prototype.toggleInventoryItem = function(_itemId, _entityId, _callback)
    {
        SQ.call(this.mSQHandle, 'onBBFusionToggleRepair', [_itemId, _entityId], function(ret)
        {
            if (ret == null || typeof ret !== 'object')
            {
                if (_callback) _callback({ repair: false, salvage: false });
                return;
            }
            if (_callback) _callback(ret);
        });
    };
})();
