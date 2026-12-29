/* BBFusion: coloured frame on every item slot whose item carries fusion affixes.
 *
 * The tier comes with the item data itself (field "bbfTier", added on the game side in
 * scripts/bbfusion/bbfusion_ui_tier.nut), so the frame is there as soon as the slot is drawn:
 * stash, paperdoll and bags, shops, loot after battle, and any other screen that fills its
 * slots through assignItemToSlot(). Nothing is replaced: the screen's own function runs first.
 */
(function ()
{
    "use strict";

    var TIERS = { magic: true, rare: true, unique: true, legendary: true };

    // The slot element among the arguments: a jQuery object, or a paperdoll slot { Container: jQuery }.
    function findSlot(_args)
    {
        for (var i = 0; i < _args.length; ++i)
        {
            var a = _args[i];
            if (!a || typeof a !== 'object') continue;
            if (a.jquery) return a;
            if (a.Container && a.Container.jquery) return a.Container;
        }
        return null;
    }

    // The item data among the arguments: a plain object with an id.
    function findItem(_args)
    {
        for (var i = 0; i < _args.length; ++i)
        {
            var a = _args[i];
            if (!a || typeof a !== 'object' || a.jquery || a.Container) continue;
            if ('id' in a) return a;
        }
        return null;
    }

    function clearMark(_slot)
    {
        _slot.children('.bbf-slot-tier').remove();
    }

    function setMark(_slot, _tier)
    {
        clearMark(_slot);
        if (!_tier) return;
        _tier = String(_tier).toLowerCase();
        if (TIERS[_tier] !== true) return;
        _slot.prepend($('<div class="bbf-slot-tier bbf-slot-tier-' + _tier + '"/>'));
    }

    function wrap(_proto)
    {
        if (_proto.hasOwnProperty('__bbfSlotTier')) return;
        _proto.__bbfSlotTier = true;

        var assign = _proto.assignItemToSlot;
        _proto.assignItemToSlot = function ()
        {
            var ret = assign.apply(this, arguments);
            try
            {
                var slot = findSlot(arguments);
                if (slot !== null)
                {
                    var item = findItem(arguments);
                    setMark(slot, item !== null && 'bbfTier' in item ? item.bbfTier : null);
                }
            }
            catch (e) {}
            return ret;
        };

        if (_proto.hasOwnProperty('removeItemFromSlot') && typeof _proto.removeItemFromSlot === 'function')
        {
            var remove = _proto.removeItemFromSlot;
            _proto.removeItemFromSlot = function ()
            {
                try
                {
                    var slot = findSlot(arguments);
                    if (slot !== null) clearMark(slot);
                }
                catch (e) {}
                return remove.apply(this, arguments);
            };
        }
    }

    // Every screen module that fills item slots, whichever mod it comes from.
    var names = [];
    try { names = Object.getOwnPropertyNames(window); } catch (e) {}
    for (var i = 0; i < names.length; ++i)
    {
        try
        {
            var ctor = window[names[i]];
            if (typeof ctor !== 'function' || !ctor.prototype) continue;
            if (!ctor.prototype.hasOwnProperty('assignItemToSlot') || typeof ctor.prototype.assignItemToSlot !== 'function') continue;
            wrap(ctor.prototype);
        }
        catch (e) {}
    }
})();
