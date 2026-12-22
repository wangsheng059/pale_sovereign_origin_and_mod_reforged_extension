// 践踏：冲锋附伤与击杀奖励。效果在 mounts_charge.nut 里读取。
this.perk_pale_trample <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        // 名称、说明、图标取自 M.registerPerks 登记的定义
        local def = ::Const.Perks.findById(::PaleSovereign.Mounts.Perk.Trample);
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
});
