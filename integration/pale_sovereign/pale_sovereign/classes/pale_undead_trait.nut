// 1.6.8 亡灵专属特质：数据在 ::PaleSovereign.UndeadTraits（undead_recruits.nut），叶子脚本只写 PaleKey
// Attack conditions are read at the point of use, including AI previews.
local S=::PaleSovereign;
local isPoisoned=function(target)
{
    local skills=target.getSkills();
    foreach(id in ["effects.bgp_undead_poison","effects.goblin_poison","effects.spider_poison",
        "effects.pale_corpse_poison","effects.pale_mount_serpent_venom_status","effects.poison"])
        if (skills.hasSkill(id)) return true;
    return false;
};
local vulnerable=function(target)
{
    local morale=target.getMoraleState(), skills=target.getSkills();
    if (morale!=::Const.MoraleState.Ignore && morale<::Const.MoraleState.Steady) return true;
    if (S.Mounts.Content.findHighestCleanseDebuff(target)!=null || isPoisoned(target)) return true;
    foreach (id in ["effects.disarmed","effects.distracted","effects.overwhelmed","effects.distracted_by_threat",
        "effects.fatigue","effects.burning","effects.charmed","effects.horrified","effects.shellshocked",
        "effects.pale_wing_injury","effects.pale_forced_landing","effects.pale_eagle_marked",
        "effects.pale_mount_nightmare_haunt_status","effects.pale_mount_frost_fang_status","effects.pale_mount_holy_charge_status"])
        if (skills.hasSkill(id)) return true;
    return skills.query(::Const.SkillType.TemporaryInjury).len()>0;
};
local holdsSpearOrPolearm=function(a)
{
    local w=S.Mounts.getMainhandMelee(a);
    return S.Mounts.isSpear(w) || S.Mounts.isPolearm(w);
};
local isHoly=function(attacker,skill)
{
    if (S.isCrusaderActor(attacker)) return true;
    if (skill==null) return false;
    local item=skill.getItem();
    return item!=null && !::MSU.isNull(item) && S.isConsecratedItem(item);
};
local isFire=@(skill,hit) S.Mounts.Content.isFireDamageHit(skill,hit);
local targeted={old_saddle=true,sky_watcher=true,vertigo=true,skel_pole_hand=true,skel_dune_marrow=true,
    archer_wing_clipper=true,sb_legion_anti_cav=true,sb_barrow_giant_bane=true,sb_hex_blight_gaze=true};

this.pale_undead_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = { PaleKey = "", PalePetMode = false, Moved=false, TurnTile=-1, TurnRound=-1, Opportunity=-1, Contact=false },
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
            _properties.Hitpoints += 7;
        else if (key == "putrid")
            _properties.Hitpoints -= 7;
        else if (key == "deathgrip")
            _properties.IsImmuneToKnockBackAndGrab = true;
        else if (key == "dense_bone")
            _properties.DamageReceivedTotalMult *= 0.94;
        else if (key == "old_drill")
        {
            _properties.MeleeSkill += 2;
            _properties.RangedSkill += 2;
            _properties.MeleeDefense += 2;
            _properties.RangedDefense += 2;
        }
        else if (key == "thick_hide")
            _properties.ThresholdToReceiveInjuryMult *= 1.15;
        else if (key == "refined_joints")
        {
            _properties.Stamina += 6;
            _properties.FatigueRecoveryRate += 1;
        }
        else if (key == "tall_frame")
        {
            _properties.MeleeDamageMult *= 1.06;
            _properties.Hitpoints += 5;
            _properties.MeleeDefense -= 3;
            _properties.RangedDefense -= 3;
        }
        else if (key == "frail_bone")
            _properties.Hitpoints -= 6;
        else if (key == "brittle")
        {
            _properties.Initiative -= 6;
            _properties.MeleeDefense -= 2;
        }
        else if (key == "sleepless")
            _properties.FatigueRecoveryRate += 2;
        else if (key == "soulfire")
            _properties.Initiative += 6;
        else if (key == "legion_discipline")
            _properties.MeleeDefense += 2 * this.countUndeadNeighbours();
        // 1.6.18 负面特质
        else if (key == "stiff_corpse")
        {
            _properties.Initiative -= 9;
            _properties.MeleeDefense -= 2;
        }
        else if (key == "broken_fingers")
            _properties.MeleeDamageMult *= 0.94;
        else if (key == "maggot_ridden")
            _properties.HitpointsMult *= 0.94;
        else if (key == "rusted_pins")
        {
            _properties.Stamina -= 6;
            _properties.FatigueRecoveryRate -= 1;
        }
        else if (key == "dim_soulfire")
        {
            _properties.Initiative -= 6;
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
                _properties.Initiative += 6;
                _properties.RangedDefense += 3;
            }
            _properties.Vision += 2;
        }
        else if (key == "former_comrade" && ::PaleSovereign.hasLivingNeighbour(this.getContainer().getActor()))
        {
            _properties.MeleeDefense += 2;
            _properties.Bravery += 3;
        }
        else if (key == "forgotten_drill")
        {
            _properties.MeleeSkill -= 3;
            _properties.RangedSkill -= 3;
        }
        // Unrooted Ghost exclusive traits (6 positive, 4 negative)
        else if (key == "ghost_ethereal")
        {
            _properties.MeleeDefense += 3;
            _properties.Initiative += 6;
        }
        else if (key == "ghost_wailing")
        {
            _properties.Bravery += 9;
            _properties.Threat += 3;
        }
        else if (key == "ghost_condensed")
        {
            _properties.Hitpoints += 6;
            _properties.DamageReceivedTotalMult *= 0.94;
        }
        else if (key == "ghost_silent_glide")
        {
            _properties.FatigueRecoveryRate += 2;
            _properties.MovementFatigueCostMult *= 0.70;
        }
        else if (key == "ghost_nightmist")
        {
            if (::PaleSovereign.Battle != null && ::PaleSovereign.Battle.Night)
            {
                _properties.MeleeSkill += 4;
                _properties.MeleeDefense += 4;
                _properties.DamageTotalMult *= 1.05;
            }
        }
        else if (key == "ghost_frayed")
        {
            _properties.Hitpoints -= 5;
            _properties.MeleeDefense -= 2;
        }
        else if (key == "ghost_faint_echo")
        {
            _properties.Bravery -= 12;
            _properties.MeleeDamageMult *= 0.94;
        }
        else if (key == "ghost_sun_shy")
        {
            if (::PaleSovereign.Battle != null && !::PaleSovereign.Battle.Night)
            {
                _properties.MeleeDefense -= 3;
                _properties.Initiative -= 9;
            }
        }
        else if (key == "ghost_stagnant")
        {
            _properties.Initiative -= 9;
            _properties.Stamina -= 6;
        }
        // 2.1.2 Expanded 4-way linkage traits (24 traits: 6 zombie, 6 skeleton, 6 archer, 6 ghost)
        else if (key == "zombie_dead_weight")
        {
            _properties.MeleeDamageMult *= 1.03;
            _properties.Stamina += 3;
        }
        else if (key == "zombie_iron_sinew")
        {
            _properties.MeleeDefense += 2;
            _properties.FatigueRecoveryRate += 1;
        }
        else if (key == "zombie_leaden_gait")
        {
            _properties.MovementFatigueCostMult *= 1.20;
            _properties.Initiative -= 6;
        }
        else if (key == "zombie_seeping_ichor")
            _properties.Hitpoints -= 4;
        else if (key == "skel_shield_lock")
        {
            local actor = this.getContainer().getActor();
            local off = actor != null && !::MSU.isNull(actor) ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            if (off != null && off.isItemType(::Const.Items.ItemType.Shield))
            {
                _properties.MeleeDefense += 2;
                _properties.RangedDefense += 2;
            }
        }
        else if (key == "skel_frost_marrow")
            _properties.Stamina += 4;
        else if (key == "skel_duelist_wrist")
        {
            _properties.MeleeSkill += 2;
            _properties.Initiative += 5;
            local actor = this.getContainer().getActor();
            local off = actor != null && !::MSU.isNull(actor) ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            if (off == null || !off.isItemType(::Const.Items.ItemType.Shield))
                _properties.MeleeDamageMult *= 1.03;
        }
        else if (key == "skel_heavy_frame")
        {
            _properties.MovementFatigueCostMult *= 1.18;
            _properties.Initiative -= 6;
        }
        else if (key == "skel_warped_hip")
        {
            _properties.MeleeDefense -= 2;
            _properties.RangedDefense -= 2;
        }
        else if (key == "archer_slit_aim")
            _properties.RangedSkill += 3;
        else if (key == "archer_hollow_watch")
            _properties.Vision += 1;
        else if (key == "archer_damp_string")
            _properties.RangedDamageMult *= 0.94;
        else if (key == "ghost_ice_shroud")
            _properties.MeleeDefense += 2;
        else if (key == "ghost_flaw_gaze")
            _properties.MeleeSkill += 3;
        else if (key == "ghost_dread_flute")
            _properties.Bravery += 6;
        else if (key == "ghost_shackle_breaker")
        {
            _properties.IsImmuneToKnockBackAndGrab = true;
            _properties.Initiative += 5;
            _properties.MovementFatigueCostMult *= 0.85;
        }
        else if (key == "ghost_beacon_mist")
            _properties.MeleeDefense -= 2;
        else if (key == "ghost_storm_rift")
        {
            _properties.Hitpoints -= 4;
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.getHitpointsMax() > 0 && actor.getHitpointsPct() < 0.75)
            {
                _properties.MeleeDefense -= 2;
                _properties.Initiative -= 6;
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
                    _properties.MeleeSkill += 3;
                    _properties.MeleeDefense += 2;
                    _properties.Bravery += 6;
                }
            }
        }
        else if (key == "sb_imperial_aegis")
        {
            _properties.MeleeDefense += 2;
            _properties.IsImmuneToKnockBackAndGrab = true;
        }
        else if (key == "sb_rusted_caparison")
        {
            _properties.DamageReceivedArmorMult *= 0.92;
            _properties.DamageReceivedDirectMult *= 0.92;
        }
        else if (key == "sb_barrow_frostbite")
        {
            _properties.Hitpoints += 7;
            _properties.MeleeDamageMult *= 1.05;
        }
        else if (key == "sb_cursed_scripture")
        {
            _properties.Bravery += 7;
            _properties.RangedDefense += 3;
            _properties.Threat += 3;
        }
        else if (key == "sb_crimson_aristocrat")
        {
            _properties.Initiative += 6;
            _properties.MeleeDefense += 2;
        }
        else if (key == "sb_chain_backlash")
        {
            _properties.Stamina -= 6;
            _properties.FatigueRecoveryRate -= 1;
        }
        else if (key == "sb_cracked_shackle")
        {
            _properties.Hitpoints -= 6;
            _properties.DamageReceivedTotalMult *= 1.05;
        }
        else if (key == "zombie_crooked_neck")
        {
            _properties.Vision -= 1;
            _properties.Initiative -= 4;
        }
        else if (key == "skel_tight_rein" || key == "archer_heavy_draw")
            _properties.Initiative -= 5;
        else if (key == "sb_hex_blight_gaze")
            _properties.Vision += 1;
        else if (key == "sb_soul_burn" && ::Tactical.isActive() && ::Time.getRound() <= 1)
            _properties.Initiative -= 6;
        else if (key == "old_saddle" || key == "vertigo" || key == "skel_pole_hand" ||
            key == "ghost_mist_shield" || key == "ghost_sanctum_burn" || key == "sb_blood_night_wing" ||
            key == "archer_shaky_wrist")
        {
            local a=this.getContainer().getActor(), M=S.Mounts, F=S.Flight;
            if (a==null || ::MSU.isNull(a)) return;
            if (key=="old_saddle" && M.isMounted(a))
            {
                _properties.MeleeSkill+=2;
                _properties.RangedSkill+=2;
            }
            else if (key=="vertigo" && F.isAirborne(a))
            {
                _properties.MeleeSkill-=3;
                _properties.RangedSkill-=3;
            }
            else if (key=="skel_pole_hand")
            {
                local w=M.getMainhandMelee(a);
                if (M.isPolearm(w) || M.isLance(w)) _properties.MeleeSkill+=2;
            }
            else if (key=="ghost_mist_shield" && F.getGhostWardCharges(a)>0)
            {
                _properties.MeleeDefense+=2;
                _properties.Initiative+=4;
            }
            else if (key=="ghost_sanctum_burn" && ::Tactical.isActive() && a.isPlacedOnMap())
            {
                local tile=a.getTile();
                for (local i=0; i<6; ++i) if (tile.hasNextTile(i))
                {
                    local next=tile.getNextTile(i);
                    if (!next.IsOccupiedByActor) continue;
                    local b=next.getEntity();
                    if (!b.isAlive() || b.isDying() || !S.isCrusaderActor(b)) continue;
                    _properties.MeleeDefense-=2;
                    break;
                }
            }
            else if (key=="sb_blood_night_wing" && ((S.Battle!=null && S.Battle.Night) || F.isFlyingRider(a)))
            {
                _properties.Initiative+=6;
                _properties.MeleeSkill+=2;
                _properties.MeleeDamageMult*=1.04;
            }
            else if (key=="archer_shaky_wrist" && ::Tactical.isActive())
            {
                local st=M.getState(a);
                if (this.m.Moved || (st!=null && st.Riding && st.Turn.Moved)) _properties.RangedSkill-=4;
            }
        }
    }

    function onTurnStart()
    {
        if (this.m.PaleKey!="archer_shaky_wrist" || this.m.TurnRound==::Time.getRound()) return;
        this.m.Moved=false;
        this.m.TurnRound=::Time.getRound();
        local a=this.getContainer().getActor();
        this.m.TurnTile=a.isPlacedOnMap()?a.getTile().ID:-1;
    }

    function onMovementFinished()
    {
        if (this.m.PaleKey!="archer_shaky_wrist" || this.m.Moved || this.m.TurnTile<0) return;
        local a=this.getContainer().getActor();
        if (a.isPlacedOnMap() && a.getTile().ID!=this.m.TurnTile)
        {
            this.m.Moved=true;
            this.getContainer().update();
        }
    }

    function onCombatFinished()
    {
        this.m.TurnRound=-1;
        this.m.TurnTile=-1;
        this.m.Moved=false;
        this.m.Opportunity=-1;
        this.m.Contact=false;
    }

    function onBeingAttacked(_attacker,_skill,_properties)
    {
        local key=this.m.PaleKey;
        if (_attacker==null || ::MSU.isNull(_attacker) || _skill==null || _skill.isRanged()) return;
        if (key=="ghost_phase_ride" && this.m.Opportunity==_attacker.getID())
            _properties.MeleeDefense+=4;
        else if (key=="sb_legion_anti_cav" && holdsSpearOrPolearm(this.getContainer().getActor()))
        {
            local M=S.Mounts, charge=M.Battle!=null?M.Battle.Charge:null;
            local dive=M.isDiveCharge(charge) && charge.Rider.getID()==_attacker.getID();
            if (M.isCavalry(_attacker) || dive || ("SoloDiver" in S.Flight && S.Flight.SoloDiver==_attacker.getID()))
                _properties.MeleeDefense+=3;
        }
    }

    function onAfterUpdate( _properties )
    {
        local key = this.m.PaleKey;
        if (key != "archer_swift_nock" && key != "archer_fractured_clavicle")
            return;
        local mult = key == "archer_swift_nock" ? 0.88 : 1.12;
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
        return ::Math.min(2, count);
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        local key = this.m.PaleKey;
        if (key=="toxic_flesh")
        {
            this.m.Contact=_skill!=null && _skill.isAttack() && !_skill.isRanged();
            return;
        }
        if (key=="zombie_crooked_neck" && _hitInfo.BodyPart==::Const.BodyPart.Head && _hitInfo.BodyDamageMult>1.0)
            _hitInfo.BodyDamageMult=1.0+(_hitInfo.BodyDamageMult-1.0)*0.80;
        else if (key=="zombie_holy_dread" && (isFire(_skill,_hitInfo) || isHoly(_attacker,_skill)))
            _properties.DamageReceivedTotalMult*=1.10;
        else if ((key=="ghost_sanctum_burn" || key=="sb_soul_burn") && isHoly(_attacker,_skill))
            _properties.DamageReceivedTotalMult*=key=="sb_soul_burn"?1.08:1.10;
        else if (key == "hollow_skull" && _hitInfo.BodyPart == ::Const.BodyPart.Head)
            _properties.DamageReceivedTotalMult *= 0.85;
        else if (key == "thick_hide" && _hitInfo.BodyPart == ::Const.BodyPart.Head && _hitInfo.BodyDamageMult > 1.0)
            _hitInfo.BodyDamageMult = 1.0 + (_hitInfo.BodyDamageMult - 1.0) * 0.85;
        else if (key == "frail_bone" && _hitInfo.DamageType == ::Const.Damage.DamageType.Blunt)
            _properties.DamageReceivedTotalMult *= 1.06;
        else if (key == "loose_skull" && _hitInfo.BodyPart == ::Const.BodyPart.Head)
            _properties.DamageReceivedTotalMult *= 1.09;
        else if (key == "cracked_ribs" && _hitInfo.BodyPart == ::Const.BodyPart.Body)
            _properties.DamageReceivedTotalMult *= 1.06;
        else if (key == "zombie_charred_crust")
        {
            local burning=isFire(_skill,_hitInfo);
            if (burning)
                _properties.DamageReceivedTotalMult *= 0.80;
            else if (_hitInfo.DamageType == ::Const.Damage.DamageType.Cutting)
                _properties.DamageReceivedTotalMult *= 0.94;
        }
        else if (key == "zombie_seeping_ichor"
            && (_hitInfo.DamageType == ::Const.Damage.DamageType.Cutting || _hitInfo.DamageType == ::Const.Damage.DamageType.Piercing))
        {
            _properties.DamageReceivedTotalMult *= 1.06;
        }
        else if (key == "ghost_beacon_mist" && _skill != null && _skill.isAttack() && !_skill.isRanged())
            _properties.DamageReceivedTotalMult *= 1.06;
        else if (key == "sb_imperial_aegis" && _hitInfo.BodyPart == ::Const.BodyPart.Head && _hitInfo.BodyDamageMult > 1.0)
            _hitInfo.BodyDamageMult = 1.0 + (_hitInfo.BodyDamageMult - 1.0) * 0.80;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (this.m.PaleKey!="toxic_flesh" || !this.m.Contact) return;
        this.m.Contact=false;
        local actor=this.getContainer().getActor();
        if (_damageHitpoints<=0 || actor==null || ::MSU.isNull(actor) || !actor.isPlacedOnMap()) return;
        foreach (enemy in S.Mounts.hostilesAt(actor))
            if (!enemy.getFlags().has("undead")) S.Mounts.Traits.fatigue(enemy,3);
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null)
            return;
        local key = this.m.PaleKey;
        if (key == "grudge" && _skill.isAttack() && this.getContainer().getActor().getHitpointsPct() < 0.5)
            _properties.DamageTotalMult *= 1.08;
        else if (key == "ghost_cold_edge" && _skill.isAttack() && !_skill.isRanged())
        {
            _properties.DamageDirectAdd += 0.06;
            _properties.DamageTotalMult *= 1.03;
        }
        else if (key == "zombie_iron_sinew" && _skill.isAttack() && !_skill.isRanged())
            _properties.DamageArmorMult *= 1.06;
        else if (key == "zombie_slaughter_instinct" && _skill.isAttack() && !_skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.getHitpointsPct() < 0.75)
        {
            _properties.MeleeSkill += 3;
            _properties.DamageTotalMult *= 1.06;
        }
        else if (key == "skel_armor_breaker" && _skill.isAttack() && !_skill.isRanged())
        {
            _properties.DamageArmorMult *= 1.09;
            _properties.DamageDirectAdd += 0.03;
        }
        else if (key == "archer_slit_aim" && _skill.isAttack() && _skill.isRanged())
            _properties.DamageDirectAdd += 0.05;
        else if (key == "archer_hollow_watch" && _skill.isAttack() && _skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.isPlacedOnMap())
        {
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap()
                && actor.getTile().getDistanceTo(_targetEntity.getTile()) >= 5)
            {
                _properties.RangedSkill += 3;
                _properties.DamageTotalMult *= 1.06;
            }
        }
        else if (key == "archer_venom_bodkin" && _skill.isAttack() && _skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            if (isPoisoned(_targetEntity))
                _properties.DamageTotalMult *= 1.06;
        }
        else if (key == "ghost_flaw_gaze" && _skill.isAttack() && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local ms = _targetEntity.getMoraleState();
            if (ms != ::Const.MoraleState.Ignore && ms < ::Const.MoraleState.Steady)
                _properties.DamageTotalMult *= 1.09;
        }
        else if (key == "sb_crimson_aristocrat" && _skill.isAttack() && !_skill.isRanged()
            && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local ts = _targetEntity.getSkills();
            if (ts != null && (ts.hasSkill("effects.bleeding") || ts.getSkillsByFunction(@(_s) _s.isType(::Const.SkillType.TemporaryInjury)).len() > 0))
            {
                _properties.MeleeSkill += 3;
                _properties.DamageTotalMult *= 1.06;
            }
        }
        else if (key=="archer_heavy_draw" && _skill.isAttack() && _skill.isRanged())
        {
            local w=S.rangedAttackWeapon(_skill), types=::Const.Items.WeaponType;
            if (w!=null && w.isWeaponType(types.Crossbow | types.Throwing))
            {
                _properties.DamageDirectAdd+=0.04;
                _properties.DamageArmorMult*=1.06;
            }
        }
        else if (key in targeted && _skill.isAttack() && _targetEntity!=null && !::MSU.isNull(_targetEntity))
        {
            local actor=this.getContainer().getActor(), target=_targetEntity;
            local M=S.Mounts, F=S.Flight, ranged=_skill.isRanged();
            if (key=="old_saddle" && !M.isMounted(actor) && (M.isCavalry(target) || F.isFlyer(target)))
                _properties.DamageTotalMult*=1.04;
            else if (key=="sky_watcher" && F.isAirborne(target))
            {
                M.addHitChance(_properties,4,ranged);
                _properties.DamageTotalMult*=1.05;
            }
            else if (key=="vertigo" && !M.isMounted(actor) && actor.isPlacedOnMap() && target.isPlacedOnMap()
                && target.getTile().Level>actor.getTile().Level)
                M.addHitChance(_properties,-3,ranged);
            else if (key=="skel_pole_hand" && !ranged && M.isCavalry(target))
            {
                local w=M.getMainhandMelee(actor);
                if (M.isPolearm(w) || M.isLance(w)) _properties.DamageTotalMult*=1.05;
            }
            else if (key=="skel_dune_marrow" && !ranged && isPoisoned(target))
                _properties.DamageTotalMult*=1.05;
            else if (key=="archer_wing_clipper" && ranged && (F.isFlyer(target) || F.getSizeValue(target)>=7))
            {
                _properties.RangedSkill+=3;
                _properties.DamageTotalMult*=1.05;
            }
            else if (key=="sb_legion_anti_cav" && !ranged && M.isCavalry(target) && holdsSpearOrPolearm(actor))
                _properties.DamageTotalMult*=1.06;
            else if (key=="sb_barrow_giant_bane" && !ranged && F.getSizeValue(target)>=7)
            {
                _properties.MeleeSkill+=3;
                _properties.DamageTotalMult*=1.06;
            }
            else if (key=="sb_hex_blight_gaze" && vulnerable(target))
                _properties.DamageTotalMult*=1.05;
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
            actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + 3));
            return;
        }
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying() || _targetEntity.isAlliedWith(actor))
            return;
        if (key == "skel_frost_marrow" && !_skill.isRanged() && !_targetEntity.getFlags().has("undead"))
        {
            _targetEntity.setFatigue(::Math.min(_targetEntity.getFatigueMax(), _targetEntity.getFatigue() + 4));
        }
        else if (key == "archer_venom_bodkin" && _skill.isRanged() && _damageInflictedHitpoints >= 6
            && !_targetEntity.getFlags().has("undead") && !_targetEntity.getCurrentProperties().IsImmuneToPoison
            && !_targetEntity.getSkills().hasSkill("effects.bgp_undead_poison") && ::Math.rand(1, 100) <= 35)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/bgp_undead_poison_effect"));
            if (!_targetEntity.isHiddenToPlayer())
            {
                try { this.spawnIcon("status_effect_54", _targetEntity.getTile()); } catch (e) {}
                try { ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_targetEntity) + " 中了尸毒（毒箭簇）"); } catch (e) {}
            }
        }
        else if (key == "ghost_dread_flute" && !_skill.isRanged() && !_targetEntity.getFlags().has("undead")
            && _targetEntity.getMoraleState() != ::Const.MoraleState.Ignore)
        {
            _targetEntity.checkMorale(-1, -3);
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
            _attacker.setFatigue(::Math.min(_attacker.getFatigueMax(), _attacker.getFatigue() + 4));
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        if (this.m.PaleKey != "sb_barrow_frostbite")
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || _targetEntity == null || ::MSU.isNull(_targetEntity) || _targetEntity.isAlliedWith(actor))
            return;
        actor.setFatigue(::Math.max(0, actor.getFatigue() - 5));
    }
});
