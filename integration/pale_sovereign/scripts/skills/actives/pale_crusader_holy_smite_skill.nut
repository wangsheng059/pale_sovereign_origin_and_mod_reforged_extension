// T4 Paladin Exemplar & Boss Grandmaster active: Holy Verdict Smite (圣光裁决).
// 4 AP / 18 Fat / Range 1 / Requires >= 2 Holy Wrath stacks (consumes 2) -> weapon hit + 28 direct holy dmg (x1.30 vs Undead = 36) + Baptism Burn + Stagger.
this.pale_crusader_holy_smite_skill <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "actives.pale_crusader_holy_smite";
        this.m.Name = "圣光裁决";
        this.m.Description = "消耗 2 层【圣怒】，将炽烈圣光灌注兵刃劈下毁灭重击：除武器伤害外额外附加 28 点无视护甲圣伤（对亡灵再乘 1.30 倍），并施加【圣洗礼】与【踉跄】。";
        this.m.KilledString = "被圣光裁决劈作两半";
        this.m.Icon = "skills/pale_crusader_holy_smite.png";
        this.m.IconDisabled = "skills/pale_crusader_holy_smite_sw.png";
        this.m.Overlay = "pale_crusader_holy_smite";
        this.m.SoundOnUse = [
            "sounds/combat/cleave_01.wav",
            "sounds/combat/cleave_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 50;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = true;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 18;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function getWrath()
    {
        return this.getContainer().getSkillByID("effects.pale_crusader_wrath");
    }

    function isUsable()
    {
        local w = this.getWrath();
        if (w == null || w.m.Stacks < 2)
            return false;
        local mh = this.getContainer().getActor().getMainhandItem();
        if (mh == null || !mh.isItemType(::Const.Items.ItemType.MeleeWeapon))
            return false;
        return this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile) || !_targetTile.IsOccupiedByActor)
            return false;
        local t = _targetTile.getEntity();
        return t != null && !::MSU.isNull(t) && t.isAlive() && !t.isDying() && !t.isAlliedWith(this.getContainer().getActor());
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        local w = this.getWrath();
        if (w != null)
            w.consumeStacks(2);

        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectChop);
        local hit = this.attackEntity(_user, target);
        ::PaleSovereign.playCrusaderSkillFX("holy_smite", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile, { Hit = hit });
        if (hit && !::MSU.isNull(target) && target.isAlive() && !target.isDying())
        {
            local holyDmg = ::PaleSovereign.isUndeadTarget(target) ? 36 : 28;
            ::PaleSovereign.directDamage(_user, this, target, holyDmg);
            if (!::MSU.isNull(target) && target.isAlive() && !target.isDying())
            {
                if (!target.getSkills().hasSkill("effects.pale_crusader_baptism_burn"))
                    target.getSkills().add(::new("scripts/skills/effects/pale_crusader_baptism_burn_effect"));
                if (!target.getSkills().hasSkill("effects.staggered"))
                    target.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
                target.setDirty(true);
            }
        }
        return hit;
    }
});
