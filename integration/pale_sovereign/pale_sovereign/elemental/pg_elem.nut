this.pg_elem <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup,{
    function create()
    {
        this.special_perk_group.create();
        this.m.ID="pg.elem";
        this.m.Name="元素之道";
        this.m.Icon="ui/perks/fh_elem_path.png";
        this.m.Chance=100;
        this.m.Tree=[[],[],[],[],[],["perk.elem_empower"],["perk.elem_mastery"]];
    }
    function getSelfMultiplier(tree)
    {
        local a=tree.getActor();
        if (!::Elemental.enabled() || !::Elemental.valid(a)) return 0.0;
        local bg=null;
        try { bg=a.getBackground(); } catch (e) { bg=null; }
        if (bg==null || ::MSU.isNull(bg)) return 0.0;
        local flags=a.getFlags(), id=bg.getID();
        if (!flags.has("FH.ElementPath"))
        {
            local chance=18;
            foreach (word in ["mage","cultist","monk","witchhunter","witch_hunter","druid","necromancer","priest","warlock","sorcerer"])
                if (id.find(word)!=null) { chance=42; break; }
            if (["background.pale_sb_hex","background.pale_nether_reaper","background.pale_mourning_banshee",
                "background.pale_void_walker","background.pale_spectral_knight"].find(id)!=null) chance=50;
            flags.set("FH.ElementPath",::Math.rand(1,100)<=chance);
        }
        return flags.get("FH.ElementPath") ? 1.0 : 0.0;
    }
});
