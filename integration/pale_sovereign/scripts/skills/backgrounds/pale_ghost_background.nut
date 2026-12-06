this.pale_ghost_background <- ::inherit("scripts/skills/backgrounds/pale_undead_background", {
    m = {},

    function create()
    {
        this.pale_undead_background.create();
        this.m.ID = "background.pale_ghost";
        this.m.Name = "无根幽魂";
        this.m.Icon = "ui/backgrounds/pale_ghost.png";
        this.m.BackgroundDescription = "一缕没有归宿的苍白游魂，借着封魂符契凝出勉强握得住兵刃的虚形。它无法穿戴任何护甲与盾牌，却能在雾气中穿梭地形、化去首击伤害。";
        this.m.PaleGhost = true;
        this.m.PaleSkeleton = false;
        this.m.PaleRanged = false;
        this.m.PaleTier = 1;
        this.m.ExcludedTalents = [::Const.Attributes.Bravery, ::Const.Attributes.RangedSkill, ::Const.Attributes.RangedDefense];
    }

    function onChangeAttributes()
    {
        local b = this.m.BaseAttributes;
        return {
            Hitpoints = [45 - b.Hitpoints[0], 55 - b.Hitpoints[1]],
            Bravery = [125 - b.Bravery[0], 135 - b.Bravery[1]],
            Stamina = [95 - b.Stamina[0], 105 - b.Stamina[1]],
            MeleeSkill = [60 - b.MeleeSkill[0], 70 - b.MeleeSkill[1]],
            RangedSkill = [-b.RangedSkill[0], -b.RangedSkill[1]],
            MeleeDefense = [25 - b.MeleeDefense[0], 35 - b.MeleeDefense[1]],
            RangedDefense = [999 - b.RangedDefense[0], 999 - b.RangedDefense[1]],
            Initiative = [95 - b.Initiative[0], 105 - b.Initiative[1]]
        };
    }

    function createPerkTreeBlueprint()
    {
        local tree = this.pale_undead_background.createPerkTreeBlueprint();
        if (tree.m.DynamicMap == null)
            tree.m.DynamicMap = {};
        tree.m.DynamicMap["pgc.rf_fighting_style"] <- ["pg.rf_swift"];
        tree.m.DynamicMap["pgc.rf_armor"] <- ["pg.rf_light_armor"];
        tree.m.DynamicMap["pgc.rf_exclusive_1"] <- ["pg.pale_undead_ghost"];
        return tree;
    }

    function getPerkGroupMultiplier( _groupID, _tree )
    {
        if (_groupID.find("pg.rf_") == 0)
        {
            local g = _groupID.slice(6);
            if (["heavy_armor", "medium_armor", "shield", "bow", "crossbow", "throwing", "ranged"].find(g) != null)
                return 0;
            if (["fast", "agile", "vicious", "sword", "dagger", "cleaver"].find(g) != null)
                return 3;
        }
        return this.pale_undead_background.getPerkGroupMultiplier(_groupID, _tree);
    }
});
