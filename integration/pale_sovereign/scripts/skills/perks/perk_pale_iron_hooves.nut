// 铁蹄冲阵：提高冲撞的重量系数、穿一格控制区、士气检定、耐久 +15%、坠马免茫然。冲锋部分在 mounts_charge.nut。
this.perk_pale_iron_hooves <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        // 名称、说明、图标取自 M.registerPerks 登记的定义
        local def = ::Const.Perks.findById(::PaleSovereign.Mounts.Perk.Hooves);
        this.m.ID = def.ID;
        this.m.Name = def.Name;
        this.m.Description = def.Tooltip;
        this.m.Icon = def.Icon;
        this.m.Type = ::Const.SkillType.Perk;
        this.m.Order = ::Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function onAdded()
    {
        ::PaleSovereign.Mounts.refreshDurabilityMax(this.getContainer().getActor());
    }

    function onRemoved()
    {
        ::PaleSovereign.Mounts.refreshDurabilityMax(this.getContainer().getActor(), false);
    }
});
