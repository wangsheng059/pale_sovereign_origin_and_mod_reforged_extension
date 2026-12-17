this.pale_tier_attack <- ::inherit("scripts/skills/effects/pale_tier_passive", {
    m = { DamageLow = 0, DamageHigh = 0, ArmorEfficiency = 1.0 },

    function create()
    {
        this.pale_tier_passive.create();
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 100;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsShowingProjectile = false;
        this.m.MinRange = 1;
    }

    function onAnySkillUsed( _skill, _target, _properties )
    {
        if (_skill != this)
            return;
        // Character properties already include contributions from the equipped weapon and empty-offhand double_grip.
        local actor = this.getContainer().getActor();
        local weapon = actor.getMainhandItem();
        if (::MSU.isKindOf(weapon, "weapon"))
        {
            _properties.DamageArmorMult = weapon.m.ArmorDamageMult > 0
                ? _properties.DamageArmorMult / weapon.m.ArmorDamageMult : 1.0;
            _properties.DamageDirectAdd -= weapon.m.DirectDamageAdd;
            _properties.HitChance[::Const.BodyPart.Head] -= weapon.m.ChanceToHitHead;
            if (!actor.isDisarmed() && ("Reach" in weapon.m) && ("Reach" in _properties)
                && weapon.isItemType(::Const.Items.ItemType.MeleeWeapon))
                _properties.Reach -= weapon.m.Reach;
        }
        // Gen 90 Step 0.1(D) Bug #3: Strip empty-offhand special.double_grip bonuses (both Reforged per-weapon and vanilla 1.25x).
        local dg = actor.getSkills().getSkillByID("special.double_grip");
        if (dg != null && dg.canDoubleGrip())
        {
            if ("applyBonusOnUpdate" in dg)
            {
                local dgProbe = {
                    MeleeDamageMult = 1.0,
                    DamageDirectAdd = 0.0,
                    Reach = 0,
                    HitChance = [0, 0]
                };
                dg.applyBonusOnUpdate(dgProbe);
                if (dgProbe.MeleeDamageMult != 0)
                    _properties.MeleeDamageMult /= dgProbe.MeleeDamageMult;
                _properties.DamageDirectAdd -= dgProbe.DamageDirectAdd;
                _properties.HitChance[::Const.BodyPart.Head] -= dgProbe.HitChance[::Const.BodyPart.Head];
                if ("Reach" in _properties)
                    _properties.Reach -= dgProbe.Reach;
            }
            else
            {
                _properties.MeleeDamageMult /= 1.25;
            }
        }
        _properties.DamageRegularMin = this.m.DamageLow;
        _properties.DamageRegularMax = this.m.DamageHigh;
        _properties.DamageArmorMult *= this.m.ArmorEfficiency;
    }
});
