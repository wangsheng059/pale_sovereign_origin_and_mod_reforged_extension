// 冠军吞魂特质，编号和说明见 pale_sovereign/souls.nut 的 S.Souls
this.pale_pet_trait <- ::inherit("scripts/skills/skill", {
    m = { Eclipse=false, Species = 0, Intercepted = false, PendingInterception = false, FirstHitRound = -1, DavkulKills = 0, PendingBansheeMelee = false,
        SwarmTriggeredThisBattle = false, FirstKillAPUsed = false, StrideSteps = 0, StrideRound = -1, LastKillID = -1 },
    function create()
    {
        this.m.Type = ::Const.SkillType.Trait;
        this.m.IsSerialized = false;
        this.m.IsStacking = false;
    }

    function configure( _species )
    {
        local soul = ::PaleSovereign.Souls[_species];
        this.m.Species = _species;
        this.m.ID = "trait.pale_soul_" + _species;
        this.m.Name = soul.Name;
        this.m.Description = soul.Desc;
        this.m.Icon = soul.Icon + ".png";
        this.m.IconDisabled = soul.Icon + "_sw.png";
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        switch (this.m.Species)
        {
            case 26:
                ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = ::MSU.Text.colorPositive("+15") + " 最大生命值" });
                ret.push({ id = 11, type = "text", icon = "ui/icons/armor_damage.png", text = ::MSU.Text.colorPositive("+15%") + " 对护甲伤害" });
                ret.push({ id = 12, type = "text", icon = "ui/icons/direct_damage.png", text = ::MSU.Text.colorPositive("+8%") + " 穿甲伤害比例" });
                ret.push({ id = 13, type = "text", icon = "ui/icons/special.png", text = "近战攻击造成生命伤害时施加 2 回合【双足飞龙剧毒】" });
                break;
            case 27:
                ret.push({ id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = ::MSU.Text.colorPositive("+5") + " 近战技能" });
                ret.push({ id = 11, type = "text", icon = "ui/icons/initiative.png", text = ::MSU.Text.colorPositive("+12") + " 主动值" });
                ret.push({ id = 12, type = "text", icon = "ui/icons/bravery.png", text = ::MSU.Text.colorPositive("+10") + " 决心" });
                ret.push({ id = 13, type = "text", icon = "ui/icons/regular_damage.png", text = "攻击生命值低于 50% 的敌人时造成的伤害 " + ::MSU.Text.colorPositive("+15%") });
                ret.push({ id = 14, type = "text", icon = "ui/icons/morale.png", text = "近战攻击造成生命伤害时使目标进行 " + ::MSU.Text.colorNegative("−10") + " 士气检定" });
                break;
            case 28:
                ret.push({ id = 10, type = "text", icon = "ui/icons/bravery.png", text = ::MSU.Text.colorPositive("+15") + " 决心" });
                ret.push({ id = 11, type = "text", icon = "ui/icons/fatigue.png", text = ::MSU.Text.colorPositive("+3") + " 每回合疲劳值恢复" });
                ret.push({ id = 12, type = "text", icon = "ui/icons/regular_damage.png", text = "周围 3 格内友方亡灵造成的伤害 " + ::MSU.Text.colorPositive("+8%") });
                ret.push({ id = 13, type = "text", icon = "ui/icons/special.png", text = "攻击命中施加 1 回合【图腾咒蚀】（近战防御、远程防御 −8，造成的伤害 −10%）" });
                break;
            case 29:
                ret.push({ id = 10, type = "text", icon = "ui/icons/vision.png", text = "不受夜间视野与命中惩罚影响，视野 " + ::MSU.Text.colorPositive("+1") });
                ret.push({ id = 11, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorPositive("+6") + " 远程防御" });
                ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "造成临时伤所需的伤害阈值 " + ::MSU.Text.colorPositive("−25%") });
                ret.push({ id = 13, type = "text", icon = "ui/icons/regular_damage.png", text = "攻击腾空、被网住或定身、或已带有临时伤的敌人时：命中率 " + ::MSU.Text.colorPositive("+10") + "、造成的伤害 " + ::MSU.Text.colorPositive("+15%") });
                break;
            case 30:
                ret.push({ id = 10, type = "text", icon = "ui/icons/vision.png", text = ::MSU.Text.colorPositive("+2") + " 视野" });
                ret.push({ id = 11, type = "text", icon = "ui/icons/initiative.png", text = ::MSU.Text.colorPositive("+15") + " 主动值" });
                ret.push({ id = 12, type = "text", icon = "ui/icons/melee_defense.png", text = ::MSU.Text.colorPositive("+5") + " 近战防御" });
                ret.push({ id = 13, type = "text", icon = "ui/icons/regular_damage.png", text = "处于更高地势或攻击腾空目标时造成的伤害 " + ::MSU.Text.colorPositive("+10%") });
                ret.push({ id = 14, type = "text", icon = "ui/icons/special.png", text = "攻击命中施加 1 回合【鹰爪失衡】（近战技能 −10，远程防御 −10，主动值 −15）" });
                break;
        }
        return ret;
    }

    function onAdded()
    {
        if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
        else if (this.m.Species == 28)
            this.syncShamanSoulAura();
    }

    function heal( _pct )
    {
        local actor = this.getContainer().getActor();
        if (!actor.isAlive() || actor.isDying())
            return;
        local amount = ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * _pct));
        actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + amount));
        actor.setDirty(true);
    }

    function onUpdate( _properties )
    {
        switch (this.m.Species)
        {
            case 1:
                _properties.IsSpecializedInShields = true;
                break;
            case 2:
                _properties.MeleeSkill += 5;
                _properties.MeleeDamageMult *= 1.1;
                break;
            case 5:
                _properties.MeleeSkill += 5;
                _properties.MeleeDefense += 5;
                _properties.Bravery += 10;
                break;
            case 6:
                _properties.Bravery += 15;
                break;
            case 8:
                if (this.getContainer().getActor().getHitpoints() * 2 < this.getContainer().getActor().getHitpointsMax())
                    _properties.MeleeDamageMult *= 1.25;
                break;
            case 9:
                _properties.Hitpoints += 30;
                _properties.IsImmuneToKnockBackAndGrab = true;
                break;
            case 11:
                _properties.Hitpoints += 15;
                _properties.DamageReceivedRangedMult *= 0.75;
                break;
            case 12:
                _properties.MeleeDefense += 7;
                _properties.RangedDefense += 7;
                break;
            case 14:
                _properties.MeleeSkill += 7;
                _properties.Initiative += 10;
                break;
            case 15:
                _properties.MeleeDefense += 5;
                _properties.DamageReceivedMeleeMult *= 0.9;
                break;
            case 16:
                _properties.Initiative += 20;
                _properties.MeleeSkill += 3;
                break;
            case 17:
                _properties.DamageReceivedTotalMult *= 0.85;
                break;
            case 18:
                _properties.DamageArmorMult *= 1.10;
                break;
            case 19:
                _properties.Bravery += 20;
                break;
            case 20:
                _properties.RangedSkill += 10;
                _properties.DamageDirectAdd += 0.10;
                break;
            case 21:
                _properties.Bravery += 20;
                if (this.m.DavkulKills > 0)
                    _properties.DamageTotalMult *= (1.0 + 0.08 * ::Math.min(4, this.m.DavkulKills));
                break;
            case 22:
                _properties.Initiative += 15;
                _properties.Bravery += 15;
                break;
            case 23:
                _properties.Bravery += 15;
                _properties.MeleeDefense += 5;
                break;
            case 24:
                _properties.Hitpoints += 20;
                _properties.Stamina += 10;
                break;
            case 25:
                _properties.HitChance[::Const.BodyPart.Head] += 15;
                _properties.DamageAgainstMult[::Const.BodyPart.Head] += 0.20;
                break;
            case 26:
                _properties.Hitpoints += 15;
                _properties.DamageArmorMult *= 1.15;
                _properties.DamageDirectAdd += 0.08;
                break;
            case 27:
                _properties.MeleeSkill += 5;
                _properties.Initiative += 12;
                _properties.Bravery += 10;
                break;
            case 28:
                _properties.Bravery += 15;
                _properties.FatigueRecoveryRate += 3;
                break;
            case 29:
                _properties.IsAffectedByNight = false;
                _properties.Vision += 1;
                _properties.RangedDefense += 6;
                _properties.ThresholdToInflictInjuryMult *= 0.75;
                break;
            case 30:
                _properties.Vision += 2;
                _properties.Initiative += 15;
                _properties.MeleeDefense += 5;
                break;
            case 31:
                _properties.Initiative += 12;
                _properties.MeleeDefense += 5;
                _properties.RangedDefense += 5;
                break;
            case 32:
                _properties.IsAffectedByNight = false;
                _properties.Bravery += 15;
                _properties.RangedDefense += 6;
                break;
            case 33:
                _properties.Hitpoints += 20;
                _properties.Stamina += 10;
                if (!::PaleSovereign.Mounts.isMounted(this.getContainer().getActor()))
                {
                    _properties.DamageReceivedMeleeMult *= 0.9;
                    _properties.DamageArmorMult *= 1.10;
                }
                break;
            case 34:
                _properties.Initiative += 15;
                _properties.MeleeSkill += 5;
                _properties.MeleeDefense += 5;
                break;
            case 36:
                _properties.Hitpoints+=25;
                _properties.Stamina+=15;
                _properties.IsImmuneToKnockBackAndGrab=true;
                break;
            case 37:
                _properties.Hitpoints+=20;
                _properties.Stamina+=15;
                _properties.DamageArmorMult*=1.15;
                break;
            case 38:
                _properties.Bravery+=20;
                break;
            case 35:
                _properties.Initiative += 15;
                _properties.RangedSkill += 8;
                _properties.MeleeDefense += 5;
                break;
        }
    }

    function stride( n = 0 )
    {
        if (this.m.StrideRound != ::Time.getRound())
        {
            this.m.StrideRound = ::Time.getRound();
            this.m.StrideSteps = 0;
        }
        this.m.StrideSteps = ::Math.max(0, this.m.StrideSteps + n);
        return ::Math.min(2, this.m.StrideSteps / 2);
    }

    function triggerSwarm( other )
    {
        if (this.m.Species != 32 || this.m.SwarmTriggeredThisBattle || other == null || ::MSU.isNull(other) || !other.isPlacedOnMap()) return;
        local actor = this.getContainer().getActor();
        if (actor.isAlliedWith(other)) return;
        this.m.SwarmTriggeredThisBattle = true;
        ::PaleSovereign.fhSwarm(actor, other.getTile());
    }

    function onCombatStarted()
    {
        this.m.Eclipse=false;
        this.m.Intercepted = false;
        this.m.PendingInterception = false;
        this.m.FirstHitRound = -1;
        this.m.DavkulKills = 0;
        this.m.SwarmTriggeredThisBattle = false;
        this.m.FirstKillAPUsed = false;
        this.m.LastKillID = -1;
        this.m.StrideSteps = 0;
        this.m.StrideRound = -1;
        if (this.m.Species == 31 || this.m.Species == 35) ::PaleSovereign.soulTerrain(this.getContainer().getActor());
        this.m.PendingBansheeMelee = false;
        if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
        else if (this.m.Species == 28)
            this.syncShamanSoulAura();
    }

    function syncClericSoulAura()
    {
        if (this.m.Species != 19 || !("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor) || !::PaleSovereign.isUndeadTarget(a))
                continue;
            if (!a.getSkills().hasSkill("effects.pale_soul_cleric_aura"))
                a.getSkills().add(::new("scripts/skills/effects/pale_soul_cleric_aura_effect"));
            else
                a.setDirty(true);
        }
    }

    function syncBansheeSoulAura( _refreshOnly = false )
    {
        if (this.m.Species != 22 || !("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local container = this.getContainer();
        local actor = container != null ? container.getActor() : null;
        if (actor == null || ::MSU.isNull(actor))
            return;
        if (!_refreshOnly && (!actor.isAlive() || !actor.isPlacedOnMap()))
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (a.isAlliedWith(actor))
                continue;
            if (!_refreshOnly && !a.getSkills().hasSkill("effects.pale_soul_banshee_aura"))
                a.getSkills().add(::new("scripts/skills/effects/pale_soul_banshee_aura_effect"));
            else if (a.getSkills().hasSkill("effects.pale_soul_banshee_aura"))
                a.setDirty(true);
        }
    }

    function syncShamanSoulAura( _refreshOnly = false )
    {
        if (this.m.Species != 28 || !("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local container = this.getContainer();
        local actor = container != null ? container.getActor() : null;
        if (actor == null || ::MSU.isNull(actor))
            return;
        if (!_refreshOnly && (!actor.isAlive() || !actor.isPlacedOnMap()))
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor) || !::PaleSovereign.isUndeadTarget(a))
                continue;
            if (!_refreshOnly && !a.getSkills().hasSkill("effects.pale_soul_shaman_aura"))
                a.getSkills().add(::new("scripts/skills/effects/pale_soul_shaman_aura_effect"));
            else if (a.getSkills().hasSkill("effects.pale_soul_shaman_aura"))
                a.setDirty(true);
        }
    }

    function onMovementStep( _tile, _levelDifference )
    {
        if (this.m.Species == 34) this.stride(1);
    }

    function onMovementFinished( _tile )
    {
        if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
        else if (this.m.Species == 28)
            this.syncShamanSoulAura();
    }

    function onDeath( _fatalityType )
    {
        if (this.m.Species == 22)
            this.syncBansheeSoulAura(true);
        else if (this.m.Species == 28)
            this.syncShamanSoulAura(true);
    }

    function hasNegativeEffectOnTarget( _target )
    {
        if (_target == null || ::MSU.isNull(_target))
            return false;
        local sk = _target.getSkills();
        if (sk == null)
            return false;
        foreach (id in [
            "effects.pale_crusader_indicted", "effects.bgp_curse_of_ages", "effects.bgp_fly_swarm",
            "effects.pale_blind", "effects.pale_wyvern_poison", "effects.pale_soul_totem_curse",
            "effects.pale_soul_eagle_offbalance", "effects.bleeding", "effects.poison", "effects.spider_poison",
            "effects.goblin_poison", "effects.dazed", "effects.rf_dazed", "effects.staggered",
            "effects.stunned", "effects.rooted", "effects.net", "effects.web", "effects.overwhelmed"
        ])
        {
            if (sk.hasSkill(id))
                return true;
        }
        return _target.getMoraleState() < ::Const.MoraleState.Steady;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null || !_skill.isAttack() || _targetEntity == null || ::MSU.isNull(_targetEntity))
            return;
        if (this.m.Species==37 && ::PaleSovereign.FH.openFlesh(_targetEntity)) _properties.DamageTotalMult*=1.15;
        else if (this.m.Species == 20 && this.hasNegativeEffectOnTarget(_targetEntity))
            _properties.DamageTotalMult *= 1.15;
        else if (this.m.Species == 23)
        {
            if (_targetEntity.getMoraleState() < ::Const.MoraleState.Steady
                || _targetEntity.getHitpoints() * 2 < _targetEntity.getHitpointsMax())
                _properties.DamageTotalMult *= 1.15;
        }
        else if (this.m.Species == 25)
        {
            if (_targetEntity.getHitpoints() * 2 < _targetEntity.getHitpointsMax())
            {
                _properties.DamageDirectAdd += 0.10;
                _properties.DamageTotalMult *= 1.15;
            }
        }
        else if (this.m.Species == 27)
        {
            if (_targetEntity.getHitpoints() * 2 < _targetEntity.getHitpointsMax())
                _properties.DamageTotalMult *= 1.15;
        }
        else if (this.m.Species == 29)
        {
            local F = ("Flight" in ::PaleSovereign) ? ::PaleSovereign.Flight : null;
            local isAir = F != null && ("isAirborne" in F) && F.isAirborne(_targetEntity);
            local isNetOrRoot = _targetEntity.getCurrentProperties().IsRooted;
            local tSk = _targetEntity.getSkills();
            if (!isNetOrRoot && tSk != null)
            {
                foreach (rid in ["effects.net", "effects.web", "effects.rooted", "effects.kraken_ensnare", "effects.serpent_ensnare"])
                {
                    if (tSk.hasSkill(rid))
                    {
                        isNetOrRoot = true;
                        break;
                    }
                }
            }
            local isInjured = tSk != null && tSk.hasSkillOfType(::Const.SkillType.TemporaryInjury);
            if (isAir || isNetOrRoot || isInjured)
            {
                _properties.MeleeSkill += 10;
                _properties.RangedSkill += 10;
                _properties.DamageTotalMult *= 1.15;
            }
        }
        else if (this.m.Species == 30)
        {
            local F = ("Flight" in ::PaleSovereign) ? ::PaleSovereign.Flight : null;
            local isAir = F != null && ("isAirborne" in F) && F.isAirborne(_targetEntity);
            local container = this.getContainer();
            local actor = container != null ? container.getActor() : null;
            local highGround = actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap() && _targetEntity.isPlacedOnMap()
                && actor.getTile().Level > _targetEntity.getTile().Level;
            if (isAir || highGround)
                _properties.DamageTotalMult *= 1.10;
        }
        else if (this.m.Species == 31 && ::PaleSovereign.soulPoisoned(_targetEntity)) _properties.DamageTotalMult *= 1.12;
        else if (this.m.Species == 32 && this.hasNegativeEffectOnTarget(_targetEntity)) _properties.DamageDirectAdd += 0.10;
        else if (this.m.Species == 34)
        {
            _properties.DamageTotalMult *= 1.0 + 0.10 * this.stride();
            local morale = _targetEntity.getMoraleState();
            if (_targetEntity.getSkills().hasSkill("effects.staggered") || morale != ::Const.MoraleState.Ignore && morale < ::Const.MoraleState.Steady)
            {
                _properties.MeleeSkill += 8;
                _properties.RangedSkill += 8;
            }
        }
        else if (this.m.Species == 35 && ::PaleSovereign.soulGoldTarget(_targetEntity)) _properties.DamageTotalMult *= 1.15;
    }

    function onTurnStart()
    {
        if (this.m.Species == 10)
            this.heal(0.1);
        else if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
        else if (this.m.Species == 23)
            this.heal(0.05);
        else if (this.m.Species == 28)
            this.syncShamanSoulAura();
    }

    function onTargetHit( _skill, _target, _part, _hp, _armor )
    {
        if (_skill == null || !_skill.isAttack())
            return;
        if (this.m.Species == 32) this.triggerSwarm(_target);
        if (this.m.Species == 31 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying()
            && !_target.isAlliedWith(this.getContainer().getActor()) && !::PaleSovereign.isUndeadTarget(_target)
            && !_target.getCurrentProperties().IsImmuneToPoison && _skill.isTargeted() && !_skill.isAOE() && ::Math.rand(1,100) <= 40)
            ::PaleSovereign.fhApplyStatus(_target, "pale_goblin_court_poison", 2);
        if (this.m.Species == 3 && _hp >= 1)
        {
            local actor = this.getContainer().getActor();
            actor.setHitpoints(::Math.minf(actor.getHitpointsMax(), actor.getHitpoints() + ::Math.max(1, ::Math.floor(_hp * 0.25))));
        }
        else if (this.m.Species == 6 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            local blind = _target.getSkills().getSkillByID("effects.pale_blind");
            if (blind == null)
                _target.getSkills().add(::new("scripts/skills/effects/pale_blind_effect"));
            else
                blind.m.Turns = 1;
        }
        else if ((this.m.Species == 21 || this.m.Species == 22) && _hp >= 1 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            if (_target.getMoraleState() != ::Const.MoraleState.Ignore)
                _target.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);
        }
        else if (this.m.Species == 24 && !_skill.isRanged() && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            local slot = _part == ::Const.BodyPart.Head ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body;
            local armorItem = _target.getItems() != null ? _target.getItems().getItemAtSlot(slot) : null;
            if (armorItem != null)
            {
                local curArmor = armorItem.getCondition();
                if (curArmor > 0)
                {
                    local shred = ::Math.min(30, ::Math.max(1, ::Math.floor(curArmor * 0.10)));
                    armorItem.setCondition(::Math.max(0, curArmor - shred));
                    _target.setDirty(true);
                }
            }
        }
        else if (this.m.Species == 26 && _hp >= 1 && !_skill.isRanged() && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            if (!_target.getCurrentProperties().IsImmuneToPoison && !_target.getFlags().has("undead"))
            {
                local poison = _target.getSkills().getSkillByID("effects.pale_wyvern_poison");
                if (poison == null)
                {
                    local pEff = ::new("scripts/skills/effects/pale_wyvern_poison_effect");
                    pEff.m.TurnsLeft = 2;
                    _target.getSkills().add(pEff);
                }
                else
                {
                    poison.m.TurnsLeft = ::Math.max(poison.m.TurnsLeft, 2);
                }
            }
        }
        else if (this.m.Species == 27 && _hp >= 1 && !_skill.isRanged() && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            if (_target.getMoraleState() != ::Const.MoraleState.Ignore)
                _target.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);
        }
        else if (this.m.Species == 28 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            local curse = _target.getSkills().getSkillByID("effects.pale_soul_totem_curse");
            if (curse == null)
                _target.getSkills().add(::new("scripts/skills/effects/pale_soul_totem_curse_effect"));
            else
                curse.m.Turns = 1;
        }
        else if (this.m.Species == 30 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            local offbal = _target.getSkills().getSkillByID("effects.pale_soul_eagle_offbalance");
            if (offbal == null)
                _target.getSkills().add(::new("scripts/skills/effects/pale_soul_eagle_offbalance_effect"));
            else
                offbal.m.Turns = 1;
        }
    }

    function onTargetKilled( _target, _skill )
    {
        if (this.m.Species == 33 || this.m.Species == 35)
        {
            local killer = this.getContainer().getActor();
            if (_target == null || ::MSU.isNull(_target) || !::BGP.wasEnemyKill(killer, _target) || _skill == null || ::MSU.isNull(_skill)
                || !_skill.isAttack() || _skill.getID().find("effects.") == 0 || this.m.LastKillID == _target.getID()) return;
            this.m.LastKillID = _target.getID();
            if (this.m.Species == 33)
            {
                local m = ::PaleSovereign.Mounts;
                if (m.isMounted(killer)) m.addMountFatigue(killer, -10);
                else killer.setFatigue(::Math.max(0, killer.getFatigue() - 10));
            }
            else if (!this.m.FirstKillAPUsed)
            {
                this.m.FirstKillAPUsed = true;
                killer.setActionPoints(::Math.min(killer.getActionPointsMax(), killer.getActionPoints() + 2));
            }
            killer.setDirty(true);
        }
        if (this.m.Species == 7)
        {
            local actor = this.getContainer().getActor();
            actor.setActionPoints(::Math.min(actor.getActionPointsMax(), actor.getActionPoints() + 3));
            actor.setDirty(true);
        }
        else if (this.m.Species == 13)
            this.heal(0.2);
        else if (this.m.Species == 21)
        {
            this.m.DavkulKills = ::Math.min(4, this.m.DavkulKills + 1);
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor))
                actor.setDirty(true);
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hit, _properties )
    {
        if (this.m.Species == 32 && _skill != null && _skill.isAttack() && !_skill.isRanged()) this.triggerSwarm(_attacker);
        this.m.PendingBansheeMelee = false;
        if (this.m.Species == 18 && _attacker != null && !::MSU.isNull(_attacker) && _skill != null && _skill.isAttack()
            && ("State" in ::Tactical) && ::Tactical.State != null && ::Time.getRound() != this.m.FirstHitRound)
        {
            _properties.DamageReceivedTotalMult *= 0.85;
        }
        else if (this.m.Species == 22 && _attacker != null && !::MSU.isNull(_attacker) && _skill != null && _skill.isAttack() && !_skill.isRanged())
        {
            this.m.PendingBansheeMelee = true;
        }
        else if (this.m.Species == 24 && _attacker != null && !::MSU.isNull(_attacker) && _skill != null && _skill.isAttack()
            && ("State" in ::Tactical) && ::Tactical.State != null && ::Time.getRound() <= 2)
        {
            _properties.DamageReceivedTotalMult *= 0.85;
        }
        this.m.PendingInterception = false;
        if (this.m.Species != 4 || this.m.Intercepted || _attacker == null || ::MSU.isNull(_attacker) || _skill == null || !_skill.isAttack())
            return;
        local container = this.getContainer();
        local actor = container != null ? container.getActor() : null;
        local chief = ::PaleSovereign.chief();
        if (actor == null || ::MSU.isNull(actor) || chief == null || ::MSU.isNull(chief) || !chief.isAlive() || !chief.isPlacedOnMap()
            || actor.getTile().getDistanceTo(chief.getTile()) != 1 || _attacker.isAlliedWith(actor))
            return;
        this.m.PendingInterception = true;
        _hit.DamageRegular *= 0.5;
        _hit.DamageArmor *= 0.5;
    }

    function onDamageReceived( _attacker, _hp, _armor )
    {
        if (this.m.Species==38 && !this.m.Eclipse && _hp>0 && ::Elemental.enabled())
        {
            local a=this.getContainer().getActor(),F=::PaleSovereign.FH;
            if (F.frontLive(a) && a.getHitpointsPct()<0.35)
            {
                this.m.Eclipse=true;
                F.frontFX(a.getTile(),"edict_ring",1.45);
                foreach (target in F.nearbyActors(a,2,false))
                {
                    ::Elemental.deal(target,a,this,7,::Math.rand(20,30),"echo",-1,false);
                    if (F.frontLive(target)) target.getSkills().add(::new("scripts/skills/effects/pale_blind_effect"));
                }
            }
        }
        if (this.m.Species == 18 && ("State" in ::Tactical) && ::Tactical.State != null)
            this.m.FirstHitRound = ::Time.getRound();
        if (this.m.PendingBansheeMelee)
        {
            this.m.PendingBansheeMelee = false;
            if (_attacker != null && !::MSU.isNull(_attacker) && _attacker.isAlive() && !_attacker.isDying()
                && _attacker.getMoraleState() != ::Const.MoraleState.Ignore)
            {
                _attacker.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);
            }
        }
        if (this.m.PendingInterception)
            this.m.Intercepted = true;
        this.m.PendingInterception = false;
    }
});
