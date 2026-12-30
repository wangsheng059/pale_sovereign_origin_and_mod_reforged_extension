// Solo Flyer #11 (2-Phase Endgame Boss): (Size 11 & Reach 11 locked, 1150 HP, 220/35 Fat, 1000 XP, 100% drops )
// Phase 1 (>40% HP): fire-immune airborne (3-tile cone) + +
// Phase 2 (<=40% HP): atomic broken-wing permanent grounded enrage -> 10 AP, +20% melee damage, knockback immune, upgraded + , p2 brushes!
this.bp_flamewing_wyvern_boss <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_bp_flamewing_wyvern_boss",
        IsWildFlyer = true,
        IsEnragedPhase2 = false
    },

    function getFlyerVariant()
    {
        return this.m.PaleFlyerVariant;
    }

    function computeRootBrush()
    {
        local v = this.m.PaleFlyerVariant;
        local suf = v == 0 ? "" : "_v" + v;
        if (this.m.IsEnragedPhase2)
            return "bust_bp_flamewing_wyvern_boss_p2" + suf;
        return "bust_bp_flamewing_wyvern_boss" + suf;
    }

    function applyFlyerVariant( _v )
    {
        local v = ::Math.max(0, ::Math.min(3, _v));
        this.m.PaleFlyerVariant = v;
        this.getFlags().set("pale_flyer_variant", v);
        local root = this.computeRootBrush();
        this.m.PaleFlightBrush = root;
        this.m.Items.getAppearance().Body = root;
        if (this.hasSprite("body"))
            this.getSprite("body").setBrush(root);
        if (this.hasSprite("injury"))
        {
            this.getSprite("injury").setBrush(this.m.IsEnragedPhase2 ? "bust_bp_flamewing_wyvern_boss_p2_injured" : "bust_bp_flamewing_wyvern_boss_injured");
        }
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            local st = ::PaleSovereign.Flight.getState(this);
            if (st != null)
                st.BaseBrush = root;
            if (st != null && "Visuals" in ::PaleSovereign.Flight && "refreshActor" in ::PaleSovereign.Flight.Visuals)
                ::PaleSovereign.Flight.Visuals.refreshActor(this);
        }
    }

    function create()
    {
        this.m.Type = "BPFlamewingWyvernBoss" in ::Const.EntityType ? ::Const.EntityType.BPFlamewingWyvernBoss : ::Const.EntityType.Lindwurm;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 1000;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(-30, -30);
        this.m.DecapitateBloodAmount = 2.0;
        this.m.IsMiniboss = true;
        this.actor.create();
        this.m.Name = "炎翼双足飞龙";
        this.m.Sound[::Const.Sound.ActorEvent.DamageReceived] = [
            "sounds/pale/flight/wyvern_hurt_01.wav",
            "sounds/pale/flight/wyvern_hurt_02.wav",
            "sounds/pale/flight/wyvern_hurt_03.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Death] = [
            "sounds/enemies/lindwurm_death_01.wav",
            "sounds/enemies/lindwurm_death_02.wav",
            "sounds/enemies/lindwurm_death_03.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Flee] = [
            "sounds/enemies/lindwurm_flee_01.wav",
            "sounds/enemies/lindwurm_flee_02.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Idle] = [
            "sounds/enemies/lindwurm_idle_01.wav",
            "sounds/enemies/lindwurm_idle_02.wav",
            "sounds/enemies/lindwurm_idle_03.wav"
        ];
        this.m.SoundPitch = 0.88;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "flamewing_boss");
        }
        this.getFlags().add("wyvern");
        this.getFlags().add("boss");
        this.getFlags().add("pale_wild_flyer");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/unhold_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleFlyerVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = ::Const.Tactical.Actor.BPFlamewingWyvernBoss.Hitpoints;
        b.Bravery = 140;
        b.Stamina = 220;
        b.MeleeSkill = 76;
        b.RangedSkill = 74;
        b.MeleeDefense = 11;
        b.RangedDefense = 5;
        b.Initiative = 120;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.Armor = [170, 280];
        b.ArmorMax = [170, 280];
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 35;
        b.Vision = 9;
        b.IsImmuneToFire = true;
        b.IsImmuneToPoison = true;
        b.IsImmuneToRoot = true;
        b.IsImmuneToDisarm = true;
        b.Reach = 11;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_beasts");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_bp_flamewing_wyvern_boss_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.80;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        this.m.Skills.add(::new("scripts/skills/actives/pale_flamewing_bite"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_flamewing_breath"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_flamewing_tail"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_fearsome"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_formidable_approach"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_menacing"));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_rattle", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
            try { o.m.RequiredDamageType = null; } catch (_e) {}
        }));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_feral_rage"));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "bp_flamewing_wyvern_boss",
                BaseBrush = this.m.PaleFlightBrush,
                SizeClass = 11
            });
        }
        this.m.BaseProperties.Reach = 11;
        this.m.CurrentProperties.Reach = 11;
        ::PaleSovereign.applySpecies(this,"flamewing_boss",["battle_forged", "stalwart", "killing_frenzy", "rf_unstoppable", "rf_vanquisher"]);
        this.m.Skills.update();
    }

    function triggerEnragedPhase2()
    {
        if (this.m.IsEnragedPhase2 || !this.isAlive() || this.isDying())
            return;
        this.m.IsEnragedPhase2 = true;
        ::PaleSovereign.applyBriefEffect(this,"flamewing_phase2");
        if(this.isPlacedOnMap()) ::PaleSovereign.playBalanceFX("break",this.getTile());
        this.getFlags().set("pale_flamewing_phase2", true);

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            local F = ::PaleSovereign.Flight;
            local st = F.getState(this);
            if (st != null)
            {
                st.PermanentGrounded = true;
                st.WingInjured = false;
            }
            if (F.isAirborne(this))
            {
                try { F.landActor(this, "scripted", null, 99); } catch (_e) {}
            }
        }

        this.m.Skills.removeByID("effects.pale_wing_injury_effect");
        this.m.Skills.removeByID("actives.pale_take_off");
        this.m.Skills.removeByID("actives.pale_wing_buffet_takeoff");
        this.m.Skills.removeByID("actives.pale_fly_over");
        this.m.Skills.removeByID("actives.pale_land");
        this.m.Skills.removeByID("actives.pale_flamewing_breath");

        local b = this.m.BaseProperties;
        b.ActionPoints = 10;
        b.Reach = 11;
        b.IsImmuneToKnockBackAndGrab = true;
        b.MeleeDamageMult *= 1.20;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);
        this.m.Skills.update();
        this.m.CurrentProperties.Reach = 11;

        if (!this.isHiddenToPlayer())
        {
            ::Sound.play("sounds/enemies/lindwurm_idle_01.wav", ::Const.Sound.Volume.Actor, this.getPos(), 0.82);
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(this) + " 双翼崩裂坠地，进入【折翼狂暴】状态！");
        }
    }

    function onDamageReceived( _attacker, _skill, _hitInfo )
    {
        local ret = this.actor.onDamageReceived(_attacker, _skill, _hitInfo);
        if (this.isAlive() && !this.isDying() && !this.m.IsEnragedPhase2)
        {
            if (this.getHitpoints() <= ::Math.floor(this.getHitpointsMax() * 0.40))
            {
                this.triggerEnragedPhase2();
            }
        }
        return ret;
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile != null)
        {
            local flip = ::Math.rand(0, 100) < 50;
            local suf = this.m.PaleFlyerVariant == 0 ? "" : "_v" + this.m.PaleFlyerVariant;
            local root = "bust_bp_flamewing_wyvern_boss_p2" + suf;
            if (!::doesBrushExist(root + "_dead"))
                root = "bust_bp_flamewing_wyvern_boss" + suf;

            local decal = _tile.spawnDetail(root + "_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Scale = 0.95;
            this.spawnTerrainDropdownEffect(_tile);

            if (_fatalityType == ::Const.FatalityType.Decapitated)
            {
                if (::doesBrushExist("bust_bp_flamewing_wyvern_boss_p2_head_bloodpool"))
                    _tile.spawnDetail("bust_bp_flamewing_wyvern_boss_p2_head_bloodpool", ::Const.Tactical.DetailFlag.Corpse, flip);
                if (::doesBrushExist(root + "_dead_head"))
                    _tile.spawnDetail(root + "_dead_head", ::Const.Tactical.DetailFlag.Corpse, flip);
            }
            else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Arrow && ::doesBrushExist(root + "_dead_arrows"))
            {
                _tile.spawnDetail(root + "_dead_arrows", ::Const.Tactical.DetailFlag.Corpse, flip);
            }
            else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Javelin && ::doesBrushExist(root + "_dead_javelin"))
            {
                _tile.spawnDetail(root + "_dead_javelin", ::Const.Tactical.DetailFlag.Corpse, flip);
            }

            local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
            _tile.Properties.set("Corpse", corpse);
            ::Tactical.Entities.addCorpse(_tile);
        }

        this.getItems().dropAll(_tile, _killer, false);
        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }

    function generateCorpse( _tile, _fatalityType, _killer )
    {
        local corpse = clone ::Const.Corpse;
        corpse.CorpseName = this.getName();
        corpse.IsHeadAttached = _fatalityType != ::Const.FatalityType.Decapitated;
        corpse.IsResurrectable = false;
        corpse.Tile = _tile;
        corpse.Items = this.getItems();
        corpse.PaleFlyerVariant <- this.m.PaleFlyerVariant;
        corpse.PaleSoloFlyerKey <- "bp_flamewing_wyvern_boss";
        return corpse;
    }

    function getLootForTile( _killer, _loot )
    {
        local ret = this.actor.getLootForTile(_killer, _loot);
        local isArena = ::Tactical.State != null && ::Tactical.State.getStrategicProperties() != null && ::Tactical.State.getStrategicProperties().IsArenaMode;
        if (isArena)
            return ret;

        // 100% guaranteed unique boss trophy drop
        ret.push(::new("scripts/items/misc/flamewing_wyvern_remains_item"));
        ret.push(::new("scripts/items/misc/wyvern_scales_item"));
        return ret;
    }
});
