// 骑战：主手近战免骑乘税；没被围时近防 +3，被围时陷阵的近防惩罚减半。效果在骑乘 racial 与 M.bog 里按 M.hasPerk 读取。
this.perk_pale_mounted_combat <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        // 名称、说明、图标取自 M.registerPerks 登记的定义
        local def = ::Const.Perks.findById(::PaleSovereign.Mounts.Perk.Combat);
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

    function syncCombatFlag( _has )
    {
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return;
        local st = ::PaleSovereign.Mounts.getState(c.getActor());
        if (st != null)
            st.HasCombat = _has;
    }

    function onAdded()
    {
        this.syncCombatFlag(true);
    }

    function onRemoved()
    {
        this.syncCombatFlag(false);
    }
});
