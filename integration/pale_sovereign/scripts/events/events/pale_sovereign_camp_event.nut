this.pale_sovereign_camp_event <- ::inherit("scripts/events/event", {
    m = { Page = "camp", Message = "", PaleArt = "camp", TierPage = 0, TierUnit = 0, TierBranch = "", PaleCampMode = false, PaleCampGroup = "亡者的营地", PaleCampHall = "总账大厅" },
    function create()
    {
        this.m.ID = "event.pale_sovereign_camp";
        this.m.Title = "亡灵主宰";
        this.m.Cooldown = 0;
        local pages = ["camp", "oath", "ranger_lead", "ruin_treasure", "camp_cache", "soul", "shovels", "evolve", "banner", "crown", "empty", "smith", "whispers", "mortuary", "parts", "porter", "lantern", "dice", "apprentice", "harvest", "result", "ascend", "tier_roster", "tier_branch", "tier_confirm", "castle", "castle_forge", "castle_tombs", "castle_barracks", "castle_sacrifice", "conquest_recruit", "conquest_governor", "soulbound", "shackle", "refine", "refine_confirm", "recruit", "limb_roster", "limb_pick", "graft_roster", "castle_salt", "castle_rite_0", "castle_rite_1", "castle_rite_2", "castle_rite_3", "castle_rite_4", "castle_rite_5"];
        // 1.7.0 其他模块登记的账簿页面
        if ("ExtraPageIDs" in ::PaleSovereign)
            pages.extend(::PaleSovereign.ExtraPageIDs);
        foreach (page in pages)
        {
            this.m.Screens.push({
                ID = page, Text = "", Image = "", List = [], Characters = [], Options = [],
                function start( _event )
                {
                    this.Options = [];
                    ::PaleSovereign.renderEvent(_event, this);
                }
            });
        }
    }

    function onDetermineStartScreen()
    {
        return this.m.Page;
    }
});
