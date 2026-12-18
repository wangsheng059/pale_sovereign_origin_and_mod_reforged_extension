// 1.6.8 亡灵专属特质：数据在 ::PaleSovereign.UndeadTraits（undead_recruits.nut），叶子脚本只写 PaleKey
this.pale_undead_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = { PaleKey = "", PalePetMode = false },
    function create()
    {
        this.character_trait.create();
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        local def = ::PaleSovereign.UndeadTraits[this.m.PaleKey];
        this.m.ID = "trait.pale_" + this.m.PaleKey;
        this.m.Name = def.Name;
        this.m.Description = def.Description;
        this.m.Excluded = clone def.Excluded;
        this.m.Icon = "ui/traits/pale_" + ("Icon" in def ? def.Icon : this.m.PaleKey) + ".png";
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        foreach (i, line in ::PaleSovereign.UndeadTraits[this.m.PaleKey].Effects)
            ret.push({ id = 10 + i, type = "text", icon = line[0], text = line[1] });
        return ret;
    }

    function onUpdate( _properties )
    {
        local key = this.m.PaleKey;
        if (key == "salted")
            _properties.Hitpoints += 12;
        else if (key == "putrid")
            _properties.Hitpoints -= 12;
        else if (key == "deathgrip")
            _properties.IsImmuneToKnockBackAndGrab = true;
        else if (key == "dense_bone")
            _properties.DamageReceivedTotalMult *= 0.90;
        else if (key == "old_drill")
        {
            _properties.MeleeSkill += 4;
            _properties.RangedSkill += 4;
            _properties.MeleeDefense += 4;
            _properties.RangedDefense += 4;
        }
        else if (key == "thick_hide")
            _properties.ThresholdToReceiveInjuryMult *= 1.25;
        else if (key == "refined_joints")
        {
            _properties.Stamina += 10;
            _properties.FatigueRecoveryRate += 2;
        }
        else if (key == "tall_frame")
        {
            _properties.MeleeDamageMult *= 1.10;
            _properties.Hitpoints += 8;
            _properties.MeleeDefense -= 5;
            _properties.RangedDefense -= 5;
        }
        else if (key == "frail_bone")
            _properties.Hitpoints -= 10;
        else if (key == "brittle")
        {
            _properties.Initiative -= 10;
            _properties.MeleeDefense -= 3;
        }
        else if (key == "sleepless")
            _properties.FatigueRecoveryRate += 3;
        else if (key == "soulfire")
            _properties.Initiative += 10;
        else if (key == "legion_discipline")
            _properties.MeleeDefense += 3 * this.countUndeadNeighbours();
        // 1.6.18 负面特质
        else if (key == "stiff_corpse")
        {
            _properties.Initiative -= 15;
            _properties.MeleeDefense -= 3;
        }
        else if (key == "broken_fingers")
            _properties.MeleeDamageMult *= 0.90;
        else if (key == "maggot_ridden")
            _properties.HitpointsMult *= 0.90;
        else if (key == "rusted_pins")
        {
            _properties.Stamina -= 10;
            _properties.FatigueRecoveryRate -= 2;
        }
        else if (key == "dim_soulfire")
        {
            _properties.Initiative -= 10;
            _properties.Vision -= 1;
        }
        else if (key == "death_indenture")
        {
            _properties.Bravery += 4;
            _properties.DailyWageMult *= 0.5;
        }
        else if (key == "fallen_saint")
            _properties.Bravery += 4;
        else if (key == "gem_eyes")
        {
            if (!this.m.PalePetMode)
            {
                _properties.Initiative += 10;
                _properties.RangedDefense += 5;
            }
            _properties.Vision += 3;
        }
        else if (key == "former_comrade" && ::PaleSovereign.hasLivingNeighbour(this.getContainer().getActor()))
        {
            _properties.MeleeDefense += 3;
            _properties.Bravery += 5;
        }
        else if (key == "forgotten_drill")
        {
            _properties.MeleeSkill -= 5;
            _properties.RangedSkill -= 5;
        }
        // Unrooted Ghost exclusive traits (6 positive, 4 negative)
        else if (key == "ghost_ethereal")
        {
            _properties.MeleeDefense += 5;
            _properties.Initiative += 10;
        }
        else if (key == "ghost_wailing")
        {
            _properties.Bravery += 15;
            _properties.Threat += 5;
        }
        else if (key == "ghost_condensed")
        {
            _properties.Hitpoints += 10;
            _properties.DamageReceivedTotalMult *= 0.90;
        }
        else if (key == "ghost_silent_glide")
        {
            _properties.FatigueRecoveryRate += 3;
            _properties.MovementFatigueCostMult *= 0.50;
        }
        else if (key == "ghost_nightmist")
        {
            if (::PaleSovereign.Battle != null && ::PaleSovereign.Battle.Night)
            {
                _properties.MeleeSkill += 8;
                _properties.MeleeDefense += 8;
                _properties.DamageTotalMult *= 1.10;
            }
        }
        else if (key == "ghost_frayed")
        {
            _properties.Hitpoints -= 8;
            _properties.MeleeDefense -= 4;
        }
        else if (key == "ghost_faint_echo")
        {
            _properties.Bravery -= 20;
            _properties.MeleeDamageMult *= 0.90;
        }
        else if (key == "ghost_sun_shy")
        {
            if (::PaleSovereign.Battle != null && !::PaleSovereign.Battle.Night)
            {
                _properties.MeleeDefense -= 5;
                _properties.Initiative -= 15;
            }
        }
        else if (key == "ghost_stagnant")
        {
            _properties.Initiative -= 15;
            _properties.Stamina -= 10;
        }
        // 2.1.2 Expanded 4-way linkage traits (24 traits: 6 zombie, 6 skeleton, 6 archer, 6 ghost)
        else if (key == "zombie_dead_weight")
        {
            _properties.MeleeDamageMult *= 1.05;
            _properties.Stamina += 5;
        }
        else if (key == "zombie_iron_sinew")
        {
            _properties.MeleeDefense += 3;
            _properties.FatigueRecoveryRate += 2;
        }
        else if (key == "zombie_leaden_gait")
        {
            _properties.MovementFatigueCostMult *= 1.35;
            _properties.Initiative -= 10;
        }
        else if (key == "zombie_seeping_ichor")
            _properties.Hitpoints -= 6;
        else if (key == "skel_shield_lock")
        {
            local actor = this.getContainer().getActor();
            local off = actor != null && !::MSU.isNull(actor) ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            if (off != null && off.isItemType(::Const.Items.ItemType.Shield))
            {
                _properties.MeleeDefense += 4;
                _properties.RangedDefense += 3;
            }
        }
        else if (key == "skel_frost_marrow")
            _properties.Stamina += 6;
        else if (key == "skel_duelist_wrist")
        {
            _properties.MeleeSkill += 4;
            _properties.Initiative += 8;
            local actor = this.getContainer().getActor();
            local off = actor != null && !::MSU.isNull(actor) ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            if (off == null || !off.isItemType(::Const.Items.ItemType.Shield))
                _properties.MeleeDamageMult *= 1.05;
        }
        else if (key == "skel_heavy_frame")
        {
            _properties.MovementFatigueCostMult *= 1.30;
            _properties.Initiative -= 10;
        }
        else if (key == "skel_warped_hip")
        {
            _properties.MeleeDefense -= 4;
            _properties.RangedDefense -= 4;
        }
        else if (key == "archer_slit_aim")
            _properties.RangedSkill += 5;
        else if (key == "archer_hollow_watch")
            _properties.Vision += 2;
        else if (key == "archer_damp_string")
            _properties.RangedDamageMult *= 0.90;
        else if (key == "ghost_ice_shroud")
            _properties.MeleeDefense += 4;
        else if (key == "ghost_flaw_gaze")
            _properties.MeleeSkill += 6;
        else if (key == "ghost_dread_flute")
            _properties.Bravery += 10;
        else if (key == "ghost_shackle_breaker")
        {
            _properties.IsImmuneToKnockBackAndGrab = true;
            _properties.IsImmuneToRoot = true;
            _properties.Initiative += 8;
            _properties.MovementFatigueCostMult *= 0.75;
        }
        else if (key == "ghost_beacon_mist")
            _properties.MeleeDefense -= 4;
        else if (key == "ghost_storm_rift")
        {
            _properties.Hitpoints -= 6;
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.getHitpointsMax() > 0 && actor.getHitpointsPct() < 0.75)
            {
                _properties.MeleeDefense -= 4;
                _properties.Initiative -= 10;
            }
        }
        // 2.1.2 Soulbound exclusive traits (6 positive, 2 negative)
        else if (key == "sb_chain_resonator")
        {
            if (::Tactical.isActive())
            {
                local actor = this.getContainer().getActor();
                local chief = ::PaleSovereign.chief();
                if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap()
                    && chief != null && !::MSU.isNull(chief) && chief.isAlive() && chief.isPlacedOnMap()
                    && actor.getTile().getDistanceTo(chief.getTile()) <= 4)
                {
                    _properties.MeleeSkill += 5;
                    _properties.MeleeDefense += 4;
                    _properties.Bravery += 10;
                }
            }
        }
        else if (key == "sb_imperial_aegis")
        {
            _properties.MeleeDefense += 4;
            _properties.IsImmuneToStun = true;
        }
        else if (key == "sb_rusted_caparison")
        {
            _properties.DamageReceivedArmorMult *= 0.85;
            _properties.DamageReceivedDirectMult *= 0.85;
        }
        else if (key == "sb_barrow_frostbite")
        {
            _properties.Hitpoints += 12;
            _properties.MeleeDamageMult *= 1.08;
        }
        else if (key == "sb_cursed_scripture")
        {
            _properties.Bravery += 12;
            _properties.RangedDefense += 6;
            _properties.Threat += 6;
        }
        else if (key == "sb_crimson_aristocrat")
        {
            _properties.Initiative += 10;
            _properties.MeleeDefense += 4;
        }
        else if (key == "sb_chain_backlash")
        {
            _properties.Stamina -= 10;
            _properties.FatigueRecoveryRate -= 2;
        }
        else if (key == "sb_cracked_shackle")
        {
            _properties.Hitpoints -= 10;
            _properties.DamageReceivedTotalMult *= 1.08;
        }
    }

    function onAfterUpdate( _properties )
    {
        local key = this.m.PaleKey;
        if (key != "archer_swift_nock" && key != "archer_fractured_clavicle")
            return;
        local mult = key == "archer_swift_nock" ? 0.80 : 1.20;
        local skills = this.getContainer().getSkillsByFunction(@(_s) _s.isActive()
            && (_s.isRanged() || _s.getID() == "actives.reload_bolt" || _s.getID() == "actives.reload_handgonne"));
        foreach (sk in skills)
            sk.m.FatigueCostMult *= mult;
    }

    function countUndeadNeighbours()
    {
        local actor = this.getContainer().getActor();
        if (!::Tactical.isActive() || !actor.isPlacedOnMap())
            return 0;
        local tile = actor.getTile();
        local count = 0;
        for (local i = 0; i < 6; ++i)
        {
            if (!tile.hasNextTile(i))
                continue;
            local next = tile.getNextTile(i);
            if (!next.IsOccupiedByActor)
                continue;
            local other = next.getEntity();
            if (other != null && other.isAlive() && other.isAlliedWith(actor) && other.getFlags().has("undead"))
                ++count;
        }
        return ::Math.min(3, count);
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        local key = this.m.PaleKey;
        if (key == "hollow_skull" && _hitInfo.BodyPart == ::Const.BodyPart.Head)
            _properties.DamageReceivedTotalMult *= 0.75;
        else if (key == "thick_hide" && _hitInfo.BodyPart == ::Const.BodyPart.Head && _hitInfo.BodyDamageMult > 1.0)
            _hitInfo.BodyDamageMult = 1.0 + (_hitInfo.BodyDamageMult - 1.0) * 0.75;
        else if (key == "frail_bone" && _hitInfo.DamageType == ::Const.Damage.DamageType.Blunt)
            _properties.DamageReceivedTotalMult *= 1.10;
        else if (key == "loose_skull" && _hitInfo.BodyPart == ::Const.BodyPart.Head)
            _properties.DamageReceivedTotalMult *= 1.15;
        else if (key == "cracked_ribs" && _hitInfo.BodyPart == ::Const.BodyPart.Body)
            _properties.DamageReceivedTotalMult *= 1.10;
        else if (key == "zombie_charred_crust")
        {
            local burning = false;
            try { burning = _hitInfo.DamageType == ::Const.Damage.DamageType.Burning; } catch (e) { burning = false; }
            if (!burning && _skill != null)
            {
                local sid = _skill.getID();
                if (sid.find("fire") != null || sid.find("flame") != null || sid.find("ignite") != null)
                    burning = true;
            }
            if (burning)
                _properties.DamageReceivedTotalMult *= 0.65;
            else if (_hitInfo.DamageType == ::Const.Damage.DamageType.Cutting)
                _properties.DamageReceivedTotalMult *= 0.90;
        }
        else if (key == "zombie_seeping_ichor"
            && (_hitInfo.DamageType == ::Const.Damage.DamageType.Cutting || _hitInfo.DamageType == ::Const.Damage.DamageType.Piercing))
        {
            _properties.DamageReceivedTotalMult *= 1.10;
        }
        else if (key == "ghost_beacon_mist" && _skill != null && _skill.isAttack() && !_skill.isRanged())
            _properties.DamageReceivedTotalMult *= 1.10;
        else if (key == "sb_imperial_aegis" && _hitInfo.BodyPart == ::Const.BodyPart.Head && _hitInfo.BodyDamageMult > 1.0)
            _hitInfo.BodyDamageMult = 1.0 + (_hitInfo.BodyDamageMult - 1.0) * 0.70;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (this.m.PaleKey != "toxic_flesh" || _damageHitpoints <= 0 || _attacker == null || ::MSU.isNull(_attacker)
            || !_attacker.isAlive() || _attacker.getFlags().has("undead") || !_attacker.isPlacedOnMap())
            return;
        local actor = this.getContainer().getActor();
        if (!actor.isPlacedOnMap() || actor.getTile().getDistanceTo(_attacker.getTile()) > 1)
            return;
        _attacker.setFatigue(::Math.min(_attacker.getFatigueMax(), _attacker.getFatigue() + 5));
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null)
            return;
        local key = this.m.PaleKey;
        if (key == "grudge" && _skill.isAttack() && this.getContainer().getActor().getHitpointsPct() < 0.5)
            _properties.DamageTotalMult *= 1.15;
        else if (key == "ghost_cold_edge" && _skill.isAttack() && !_skill.isRanged())
        {
            _properties.DamageDirectAdd += 0.10;
            _properties.DamageTotalMult *= 1.05;
        }
        else if (key == "zombie_iron_sinew" && _skill.isAttack() && !_skill.isRanged())
            _properties.DamageArmorMult *= 1.10;
        else if (key == "zombie_slaughter_instinct" && _skill.isAttack() && !_skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.getHitpointsPct() < 0.75)
        {
            _properties.MeleeSkill += 6;
            _properties.DamageTotalMult *= 1.10;
        }
        else if (key == "skel_armor_breaker" && _skill.isAttack() && !_skill.isRanged())
        {
            _properties.DamageArmorMult *= 1.15;
            _properties.DamageDirectAdd += 0.05;
        }
        else if (key == "archer_slit_aim" && _skill.isAttack() && _skill.isRanged())
            _properties.DamageDirectAdd += 0.08;
        else if (key == "archer_hollow_watch" && _skill.isAttack() && _skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.isPlacedOnMap())
        {
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap()
                && actor.getTile().getDistanceTo(_targetEntity.getTile()) >= 5)
            {
                _properties.RangedSkill += 5;
                _properties.DamageTotalMult *= 1.10;
            }
        }
        else if (key == "archer_venom_bodkin" && _skill.isAttack() && _skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local ts = _targetEntity.getSkills();
            if (ts != null && (ts.hasSkill("effects.bgp_undead_poison") || ts.hasSkill("effects.goblin_poison") || ts.hasSkill("effects.spider_poison")))
                _properties.DamageTotalMult *= 1.10;
        }
        else if (key == "ghost_flaw_gaze" && _skill.isAttack() && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local ms = _targetEntity.getMoraleState();
            if (ms != ::Const.MoraleState.Ignore && ms < ::Const.MoraleState.Steady)
                _properties.DamageTotalMult *= 1.15;
        }
        else if (key == "sb_crimson_aristocrat" && _skill.isAttack() && !_skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local ts = _targetEntity.getSkills();
            if (ts != null && (ts.hasSkill("effects.bleeding") || ts.getSkillsByFunction(@(_s) _s.isType(::Const.SkillType.TemporaryInjury)).len() > 0))
            {
                _properties.MeleeSkill += 6;
                _properties.DamageTotalMult *= 1.10;
            }
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill == null || !_skill.isAttack())
            return;
        local key = this.m.PaleKey;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        if (key == "gnawing" && !_skill.isRanged())
        {
            actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + 5));
            return;
        }
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying() || _targetEntity.isAlliedWith(actor))
            return;
        if (key == "skel_frost_marrow" && !_skill.isRanged() && !_targetEntity.getFlags().has("undead"))
        {
            _targetEntity.setFatigue(::Math.min(_targetEntity.getFatigueMax(), _targetEntity.getFatigue() + 6));
        }
        else if (key == "archer_venom_bodkin" && _skill.isRanged() && _damageInflictedHitpoints >= 6
            && !_targetEntity.getFlags().has("undead") && !_targetEntity.getCurrentProperties().IsImmuneToPoison
            && !_targetEntity.getSkills().hasSkill("effects.bgp_undead_poison") && ::Math.rand(1, 100) <= 50)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/bgp_undead_poison_effect"));
            if (!_targetEntity.isHiddenToPlayer())
            {
                try { this.spawnIcon("status_effect_54", _targetEntity.getTile()); } catch (e) {}
                try { ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_targetEntity) + " 中了尸毒（涂毒旧簇）"); } catch (e) {}
            }
        }
        else if (key == "ghost_dread_flute" && !_skill.isRanged() && !_targetEntity.getFlags().has("undead")
            && _targetEntity.getMoraleState() != ::Const.MoraleState.Ignore)
        {
            _targetEntity.checkMorale(-1, -5);
        }
    }

    function onMissed( _attacker, _skill )
    {
        if (this.m.PaleKey != "ghost_ice_shroud" || _skill == null || !_skill.isAttack() || _skill.isRanged())
            return;
        if (_attacker == null || ::MSU.isNull(_attacker) || !_attacker.isAlive() || _attacker.getFlags().has("undead"))
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap() || !_attacker.isPlacedOnMap())
            return;
        if (actor.getTile().getDistanceTo(_attacker.getTile()) <= 2)
            _attacker.setFatigue(::Math.min(_attacker.getFatigueMax(), _attacker.getFatigue() + 6));
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        if (this.m.PaleKey != "sb_barrow_frostbite")
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || _targetEntity == null || ::MSU.isNull(_targetEntity) || _targetEntity.isAlliedWith(actor))
            return;
        actor.setFatigue(::Math.max(0, actor.getFatigue() - 8));
    }
});
