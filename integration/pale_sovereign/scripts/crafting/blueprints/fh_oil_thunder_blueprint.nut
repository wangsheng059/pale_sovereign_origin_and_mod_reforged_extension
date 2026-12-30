this.fh_oil_thunder_blueprint <- ::inherit("scripts/crafting/blueprint",{
    m={},
    function create()
    {
        this.blueprint.create();
        this.m.ID="blueprint.fh_oil_thunder";
        this.m.PreviewCraftable=::new("scripts/items/misc/fh_oil_thunder");
        this.m.Cost=160;
        this.init([{Script="scripts/items/misc/rock_unhold_core",Num=1}]);
    }
    function getName()
    {
        return this.blueprint.getName()+" ×3";
    }
    function onCraft(_stash)
    {
        local rel=::Elemental.enabled() ? "misc/fh_oil_thunder" : "misc/poison_gland_item";
        local script="scripts/items/"+rel;
        for (local i=0;i<3;++i)
        {
            local item=::new(script);
            if (_stash!=null && _stash.add(item)!=null) continue;
            local placed=false;
            if (_stash!=null)
            {
                local was=false;
                try { was=_stash.isResizable(); } catch (e) {}
                try
                {
                    _stash.setResizable(true);
                    placed=_stash.add(item)!=null;
                    _stash.setResizable(was);
                }
                catch (e)
                {
                    try { _stash.setResizable(was); } catch (e2) {}
                }
            }
            if (!placed && "PaleSovereign" in ::getroottable() && "pendingItem" in ::PaleSovereign)
            {
                local S=::PaleSovereign;
                if ("SharedRewardItems" in S && S.SharedRewardItems.find(rel)==null) S.SharedRewardItems.push(rel);
                S.pendingItem(rel,1);
            }
        }
    }
});
