// 骑射：主手远程免骑乘税、远程命中 +5、驰射。效果在 mounts_hooks.nut 里读取。
this.perk_pale_mounted_archery <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        // 名称、说明、图标取自 M.registerPerks 登记的定义
        local def = ::Const.Perks.findById(::PaleSovereign.Mounts.Perk.Archery);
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
