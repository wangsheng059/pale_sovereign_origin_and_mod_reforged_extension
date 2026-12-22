// 回马：给骑手技能。
this.perk_pale_wheel_about <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        // 名称、说明、图标取自 M.registerPerks 登记的定义
        local def = ::Const.Perks.findById(::PaleSovereign.Mounts.Perk.Wheel);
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
        if (!this.getContainer().hasSkill(::PaleSovereign.Mounts.WheelID))
            this.getContainer().add(::new("scripts/skills/actives/pale_wheel_about"));
    }

    function onRemoved()
    {
        this.getContainer().removeByID(::PaleSovereign.Mounts.WheelID);
    }
});
