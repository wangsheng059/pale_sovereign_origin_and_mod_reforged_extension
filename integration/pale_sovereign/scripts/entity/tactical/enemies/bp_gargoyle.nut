// Solo Flyer #6: (Size 5 + SelfWeight 14 => Hover Upkeep 19, 165 HP, 140/20 Fat, FatigueEffectMult = 1.0, 320 XP)
this.bp_gargoyle <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_bp_gargoyle",
        IsWildFlyer = true
    },

    function getFlyerVariant()
    {
        return this.m.PaleFlyerVariant;
    }

    function applyFlyerVariant( _v )
    {
        local v = ::Math.max(0, ::Math.min(3, _v));
        this.m.PaleFlyerVariant = v;
        this.getFlags().set("pale_flyer_variant", v);
        local root = "bust_bp_gargoyle" + (v == 0 ? "" : "_v" + v);
        this.m.PaleFlightBrush = root;
        this.m.Items.getAppearance().Body = root;
        if (this.hasSprite("body"))
            this.getSprite("body").setBrush(root);
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            local st = ::PaleSovereign.Flight.getState(this);
            if (st != null)
                st.BaseBrush = root;
            if ("Visuals" in ::PaleSovereign.Flight && "syncActor" in ::PaleSovereign.Flight.Visuals)
                ::PaleSovereign.Flight.Visuals.syncActor(this);
        }
    }

    function create()
    {
        this.m.Type = "BPGargoyle" in ::Const.EntityType ? ::Const.EntityType.BPGargoyle : ::Const.EntityType.SandGolem;
        this.m.BloodType = "Sand" in ::Const.BloodType ? ::Const.BloodType.Sand : ::Const.BloodType.None;
        this.m.MoraleState = ::Const.MoraleState.Ignore;
        this.m.XP = 320;
        this.actor.create();
        this.m.Name = "石像鬼";
        this.m.Sound[::Const.Sound.ActorEvent.DamageReceived] = [
            "sounds/enemies/dlc6/sand_golem_hurt_01.wav",
            "sounds/enemies/dlc6/sand_golem_hurt_02.wav",
            "sounds/enemies/dlc6/sand_golem_hurt_03.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Death] = [
            "sounds/enemies/dlc6/sand_golem_death_01.wav",
            "sounds/enemies/dlc6/sand_golem_death_02.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Idle] = [
            "sounds/enemies/dlc6/sand_golem_idle_01.wav",
            "sounds/enemies/dlc6/sand_golem_idle_02.wav"
        ];
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "gargoyle");
        }
        this.getFlags().add("gargoyle");
        this.getFlags().add("pale_wild_flyer");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/direwolf_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleFlyerVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = ::Const.Tactical.Actor.BPGargoyle.Hitpoints;
        b.Bravery = 110;
        b.Stamina = 140;
        b.MeleeSkill = 70;
        b.RangedSkill = 0;
        b.MeleeDefense = 10;
        b.RangedDefense = 10;
        b.Initiative = 95;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 0.0;
        b.Armor = ::Elemental.enabled() ? clone ::Const.Tactical.Actor.BPGargoyle.Armor : [140, 170];
        b.ArmorMax = ::Elemental.enabled() ? clone ::Const.Tactical.Actor.BPGargoyle.Armor : [140, 170];
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 20;
        b.Vision = 8;
        b.IsImmuneToBleeding = true;
        b.IsImmuneToPoison = true;
        b.IsAffectedByInjuries = false;
        b.IsAffectedByNight = false;
        b.IsImmuneToDisarm = true;
        b.Reach = 5;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_beasts");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_bp_gargoyle_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.60;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        this.m.Skills.add(::new("scripts/skills/actives/pale_gargoyle_smash"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_gargoyle_petrify"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_stalwart"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_dent_armor"));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_concussive_strikes", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
            try { o.m.RequiredDamageType = null; } catch (_e) {}
        }));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_rattle", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
            try { o.m.RequiredDamageType = null; } catch (_e) {}
        }));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "bp_gargoyle",
                BaseBrush = this.m.PaleFlightBrush,
                SizeClass = 5,
                SelfWeight = 14
            });
        }
        ::PaleSovereign.applySpecies(this,"gargoyle_stone",[]);
        this.m.Skills.update();
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");
        if (!this.m.Skills.hasSkill("perk.fearsome"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_fearsome"));
        if (!this.m.Skills.hasSkill("perk.crippling_strikes"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.update();
        return true;
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile != null)
        {
            local flip = ::Math.rand(0, 100) < 50;
            local suf = this.m.PaleFlyerVariant == 0 ? "" : "_v" + this.m.PaleFlyerVariant;
            local root = "bust_bp_gargoyle" + suf;
            local decal = _tile.spawnDetail(root + "_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Scale = 0.9;
            this.spawnTerrainDropdownEffect(_tile);

            if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Arrow && ::doesBrushExist(root + "_dead_arrows"))
                _tile.spawnDetail(root + "_dead_arrows", ::Const.Tactical.DetailFlag.Corpse, flip);
            else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Javelin && ::doesBrushExist(root + "_dead_javelin"))
                _tile.spawnDetail(root + "_dead_javelin", ::Const.Tactical.DetailFlag.Corpse, flip);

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
        corpse.IsHeadAttached = true;
        corpse.IsResurrectable = false;
        corpse.Tile = _tile;
        corpse.Items = this.getItems();
        corpse.PaleFlyerVariant <- this.m.PaleFlyerVariant;
        corpse.PaleSoloFlyerKey <- "bp_gargoyle";
        return corpse;
    }

    function getLootForTile( _killer, _loot )
    {
        local ret = this.actor.getLootForTile(_killer, _loot);
        local isArena = ::Tactical.State != null && ::Tactical.State.getStrategicProperties() != null && ::Tactical.State.getStrategicProperties().IsArenaMode;
        if (isArena)
            return ret;

        if (_killer == null || _killer.getFaction() == ::Const.Faction.Player || _killer.getFaction() == ::Const.Faction.PlayerAnimals)
        {
            local n = 1 + (!::Tactical.State.isScenarioMode() && ::Math.rand(1, 100) <= ::World.Assets.getExtraLootChance() ? 1 : 0);
            for (local i = 0; i < n; ++i)
            {
                if (::Math.rand(1, 100) <= 60)
                    ret.push(::new("scripts/items/misc/gargoyle_obsidian_item"));
            }
        }
        return ret;
    }
});
