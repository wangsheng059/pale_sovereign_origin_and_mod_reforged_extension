// T3 Paladin active: Baptism of Mercy (怜悯洗礼).
// Ally: cleanses bleed/poison/sleep/daze + 1-turn -15% dmg ward; Enemy Undead: 2-turn 18 direct holy burn/turn.
this.pale_crusader_mercy_skill <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_mercy";
        this.m.Name = "怜悯洗礼";
        this.m.Description = "对盟友降下怜悯圣光清除流血、中毒、睡眠与茫然并赋予 1 回合【圣光护体】；对敌方亡灵降下【圣洗礼】，持续灼烧其死灵残躯。";
        this.m.Icon = "skills/pale_crusader_mercy.png";
        this.m.IconDisabled = "skills/pale_crusader_mercy_sw.png";
        this.m.Overlay = "pale_crusader_mercy";
        this.m.SoundOnUse = [
            "sounds/combat/inspire_01.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 8;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 18;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 4;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function onCombatStarted() { this.m.CooldownLeft = 0; }
    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            --this.m.CooldownLeft;
    }

    function isUsable()
    {
        return this.m.CooldownLeft <= 0 && this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile) || !_targetTile.IsOccupiedByActor)
            return false;
        local t = _targetTile.getEntity();
        local user = this.getContainer().getActor();
        if (t == null || ::MSU.isNull(t) || !t.isAlive() || t.isDying())
            return false;
        if (t.isAlliedWith(user))
            return true;
        return ::PaleSovereign.isUndeadTarget(t);
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        this.m.CooldownLeft = 3; // 2-round cooldown

        if (target.isAlliedWith(_user))
        {
            local sk = target.getSkills();
            foreach (id in ["effects.bleeding", "effects.spider_poison", "effects.goblin_poison", "effects.poison", "effects.sleeping", "effects.dazed", "effects.rf_dazed"])
            {
                while (sk.hasSkill(id))
                    sk.removeByID(id);
            }
            local w = sk.getSkillByID("effects.pale_crusader_light_shield");
            if (w != null)
                w.m.TurnsLeft = 1;
            else
                sk.add(::new("scripts/skills/effects/pale_crusader_light_shield_effect"));
            target.setDirty(true);
            ::Elemental.support(_user,this,[target],1,5,8);
            ::PaleSovereign.playCrusaderSkillFX("mercy_ally", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        }
        else
        {
            ::PaleSovereign.playCrusaderSkillFX("mercy_undead", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
            if (::Elemental.enabled()) ::Elemental.deal(target,_user,this,6,13,"direct",0,true);
            else ::PaleSovereign.directDamage(_user, this, target, 13);
            if (!::MSU.isNull(target) && target.isAlive() && !target.isDying())
            {
                local b = target.getSkills().getSkillByID("effects.pale_crusader_baptism_burn");
                if (b != null)
                    b.m.TurnsLeft = 2;
                else
                    target.getSkills().add(::new("scripts/skills/effects/pale_crusader_baptism_burn_effect"));
                ::Elemental.tagSource(target,_user,"effects.pale_crusader_baptism_burn");
                target.setDirty(true);
            }
        }
        return true;
    }
});
