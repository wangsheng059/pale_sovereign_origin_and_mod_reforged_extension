// Solo Flyer #5: (Size 7 Large per #128, 240 HP, 140/24 Fat, 330 XP, Eagle Mark + Frost Unbalance on pounce, snow immune)
this.frost_eagle <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_frost_eagle",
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
        local root = "bust_frost_eagle" + (v == 0 ? "" : "_v" + v);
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
        this.m.Type = "FrostEagle" in ::Const.EntityType ? ::Const.EntityType.FrostEagle : ::Const.EntityType.Direwolf;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Elemental.enabled() ? ::Const.Tactical.Actor.FrostEagle.XP : 330;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(-15, -15);
        this.m.DecapitateBloodAmount = 1.0;
        this.actor.create();
        this.m.Name = "荒野寒岭巨鹰";
        this.m.SoundPitch = 0.96;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "frost_eagle");
        }
        this.getFlags().add("raptor");
        this.getFlags().add("pale_wild_flyer");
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
        b.Hitpoints = ::Const.Tactical.Actor.FrostEagle.Hitpoints;
        b.Bravery = 90;
        b.Stamina = 140;
        b.MeleeSkill = 72;
        b.RangedSkill = 0;
        b.MeleeDefense = 20;
        b.RangedDefense = 10;
        b.Initiative = 145;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.Armor = [65, 80];
        b.ArmorMax = [65, 80];
        b.ActionPoints = 10;
        b.FatigueRecoveryRate = 24;
        b.Vision = 9;
        b.IsImmuneToDisarm = true;
        b.Reach = 7;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = clone ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = clone ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_beasts");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_frost_eagle_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.60;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        local peck = ::new("scripts/skills/actives/pale_frost_peck");
        peck.setFrostRaven(false);
        this.m.Skills.add(peck);

        local scratch = ::new("scripts/skills/actives/pale_eagle_scratch");
        scratch.setFrost(true);
        this.m.Skills.add(scratch);

        this.m.Skills.add(::new("scripts/skills/perks/perk_backstabber"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_relentless"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_formidable_approach"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fearsome"));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "frost_eagle",
                BaseBrush = this.m.PaleFlightBrush,
                SizeClass = 7
            });
        }
        this.m.BaseProperties.Reach = 7;
        this.m.CurrentProperties.Reach = 7;
        ::PaleSovereign.applySpecies(this,"frost_eagle",[]);
        this.m.Skills.update();
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");
        if (!this.m.Skills.hasSkill("perk.head_hunter"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_head_hunter"));
        if (!this.m.Skills.hasSkill("perk.nine_lives"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_nine_lives"));
        this.m.Skills.update();
        return true;
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile != null)
        {
            local flip = ::Math.rand(0, 100) < 50;
            local suf = this.m.PaleFlyerVariant == 0 ? "" : "_v" + this.m.PaleFlyerVariant;
            local root = "bust_frost_eagle" + suf;
            local decal = _tile.spawnDetail(root + "_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Scale = 0.9;
            this.spawnTerrainDropdownEffect(_tile);

            if (_fatalityType == ::Const.FatalityType.Decapitated)
            {
                if (::doesBrushExist("bust_frost_eagle_head_bloodpool"))
                    _tile.spawnDetail("bust_frost_eagle_head_bloodpool", ::Const.Tactical.DetailFlag.Corpse, flip);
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
        corpse.PaleSoloFlyerKey <- "frost_eagle";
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
                if (::Math.rand(1, 100) <= 55)
                    ret.push(::new("scripts/items/misc/frost_eagle_plumes_item"));
            }
        }
        return ret;
    }
});
