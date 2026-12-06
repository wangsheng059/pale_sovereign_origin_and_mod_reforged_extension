// Unarmed backup melee skill granted by perk.pale_ud_ghastly_edge (4 AP, 10 Fat, 15-25 armor-ignoring damage).
this.pale_ghost_touch <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_ghost_touch";
        this.m.Name = "鬼触";
        this.m.Description = "无根幽魂伸出冰冷的灵体利爪直透胸腔，完全无视护甲，且不受触及距离劣势影响（仅空手时可用）。";
        this.m.Icon = "skills/active_40.png";
        this.m.IconDisabled = "skills/active_40_sw.png";
        this.m.Overlay = "active_40";
        this.m.SoundOnUse = [
            "sounds/enemies/ghastly_touch_01.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.IsSerialized = false;
        this.m.DirectDamageMult = 1.0;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.add(::Const.Damage.DamageType.None);
    }

    function isHidden()
    {
        if (this.getContainer() == null)
            return true;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return true;
        return actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) != null;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/direct_damage.png", text = "造成 15–25 点完全无视护甲的魂伤，不受触及距离劣势影响。" });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == this)
        {
            _properties.DamageRegularMin = 15;
            _properties.DamageRegularMax = 25;
            _properties.DamageRegularMult = 1.0;
            _properties.DamageArmorMult = 0.0;
            _properties.DamageDirectMult = 1.0;
            _properties.IsAffectedByReach = false;
        }
    }

    function onUse( _user, _targetTile )
    {
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
