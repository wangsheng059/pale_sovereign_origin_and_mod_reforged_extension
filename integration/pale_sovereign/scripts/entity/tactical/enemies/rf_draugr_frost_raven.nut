// Solo Flyer #9: (Size 3, non-mount undead flyer, 120 HP, 120/20 Fat, FatigueEffectMult = 1.0, 230 XP)
this.rf_draugr_frost_raven <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_rf_draugr_frost_raven",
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
        local root = "bust_rf_draugr_frost_raven" + (v == 0 ? "" : "_v" + v);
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
        this.m.Type = "RFDraugrFrostRaven" in ::Const.EntityType ? ::Const.EntityType.RFDraugrFrostRaven : ::Const.EntityType.Direwolf;
        this.m.BloodType = ::Const.BloodType.Bones;
        this.m.MoraleState = ::Const.MoraleState.Ignore;
        this.m.XP = 230;
        this.actor.create();
        this.m.Name = "霜翼渡鸦";
        this.m.SoundPitch = 1.0;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "frost_raven");
        }
        this.getFlags().add("undead");
        this.getFlags().add("frost_raven");
        this.getFlags().add("pale_wild_flyer");
        this.getFlags().set("pale_cannot_saddle", true);
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/direwolf_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleFlyerVariant = ::Math.rand(0, 3);
    }

    function onMovementStep( _tile, _levelDifference )
    {
        return ::PaleSovereign.snowMovement(this,_tile,_levelDifference,false);
    }

    function onMovementUndo( _tile, _levelDifference )
    {
        return ::PaleSovereign.snowMovement(this,_tile,_levelDifference,true);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 120;
        b.Bravery = 100;
        b.Stamina = 120;
        b.MeleeSkill = 68;
        b.RangedSkill = 62;
        b.MeleeDefense = 22;
        b.RangedDefense = 20;
        b.Initiative = 148;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 0.0;
        b.Armor = [20, 30];
        b.ArmorMax = [20, 30];
        b.ActionPoints = 10;
        b.FatigueRecoveryRate = 20;
        b.Vision = 9;
        b.IsImmuneToBleeding = true;
        b.IsImmuneToPoison = true;
        b.IsAffectedByNight = false;
        b.IsAffectedByInjuries = false;
        b.IsImmuneToDisarm = true;
        b.Reach = 3;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = clone ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = clone ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_undead");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_rf_draugr_frost_raven_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.52;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        local peck = ::new("scripts/skills/actives/pale_frost_peck");
        peck.setFrostRaven(true);
        this.m.Skills.add(peck);
        this.m.Skills.add(::new("scripts/skills/actives/pale_frost_raven_cry"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_backstabber"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_from_all_sides", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
        }));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "rf_draugr_frost_raven",
                BaseBrush = this.m.PaleFlightBrush
            });
        }
        ::PaleSovereign.applySpecies(this,"frost_raven",["relentless"]);
        this.m.Skills.update();
    }

    function onDamageReceived( _attacker, _skill, _hitInfo )
    {
        if (_hitInfo != null && (_hitInfo.DamageType == ::Const.Damage.DamageType.Burning
            || _hitInfo.Injuries == ::Const.Injury.BurningBody
            || _hitInfo.Injuries == ::Const.Injury.BurningHead
            || _hitInfo.Injuries == ::Const.Injury.BurningAndPiercingBody
            || _hitInfo.Injuries == ::Const.Injury.BurningAndPiercingHead))
        {
            _hitInfo.DamageRegular = ::Elemental.packetFloor(_hitInfo.DamageRegular * 1.33);
        }
        return this.actor.onDamageReceived(_attacker, _skill, _hitInfo);
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile != null)
        {
            local flip = ::Math.rand(0, 100) < 50;
            local suf = this.m.PaleFlyerVariant == 0 ? "" : "_v" + this.m.PaleFlyerVariant;
            local root = "bust_rf_draugr_frost_raven" + suf;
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
        corpse.PaleSoloFlyerKey <- "rf_draugr_frost_raven";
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
                if (::Math.rand(1, 100) <= 50)
                    ret.push(::new("scripts/items/misc/frost_raven_feathers_item"));
            }
        }
        return ret;
    }
});
