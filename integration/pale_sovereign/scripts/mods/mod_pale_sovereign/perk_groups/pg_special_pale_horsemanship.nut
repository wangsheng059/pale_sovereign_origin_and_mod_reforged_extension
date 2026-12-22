// 「骑术」特技组。M.NaturalPerkRolls 打开前不会自然刷出，概率按 §7.2 由 M.getPerkChance 给出。
this.pg_special_pale_horsemanship <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
    m = {},

    function create()
    {
        this.special_perk_group.create();
        local perk = ::PaleSovereign.Mounts.Perk;
        this.m.ID = ::PaleSovereign.Mounts.PerkGroupID;
        this.m.Name = "骑术";
        this.m.Icon = "ui/perks/perk_37.png";
        this.m.Chance = 0;
        this.m.Tree = [[], [perk.Combat], [perk.Archery], [perk.Trample], [perk.Wheel], [perk.Hooves], []];
    }

    function calculateChance( _perkTree )
    {
        local M = ::PaleSovereign.Mounts;
        return M.NaturalPerkRolls ? M.getPerkChance(_perkTree.getActor()) : 0;
    }
});
