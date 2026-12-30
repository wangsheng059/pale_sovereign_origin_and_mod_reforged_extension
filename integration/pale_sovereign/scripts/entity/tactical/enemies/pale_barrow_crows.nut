// Solo Flyer #10: (Size 3, non-mount T1 scout flying pet/enemy, 115 HP, 120/20 Fat, FatigueEffectMult = 1.0, 220 XP, no pounce, Blind + Peck)
this.pale_barrow_crows <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_pale_barrow_crows",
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
        local root = "bust_pale_barrow_crows" + (v == 0 ? "" : "_v" + v);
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
        this.m.Type = "PaleBarrowCrows" in ::Const.EntityType ? ::Const.EntityType.PaleBarrowCrows : ::Const.EntityType.Direwolf;
        this.m.BloodType = ::Const.BloodType.Bones;
        this.m.MoraleState = ::Const.MoraleState.Ignore;
        this.m.XP = 220;
        this.actor.create();
        this.m.Name = "荒坟鸦群";
        this.m.SoundPitch = 1.0;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "barrow_crows");
        }
        this.getFlags().add("undead");
        this.getFlags().add("crow_swarm");
        this.getFlags().add("pale_wild_flyer");
        this.getFlags().set("pale_cannot_saddle", true);
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/direwolf_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleFlyerVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 115;
        b.Bravery = 100;
        b.Stamina = 120;
        b.MeleeSkill = 64;
        b.RangedSkill = 0;
        b.MeleeDefense = 24;
        b.RangedDefense = 25;
        b.Initiative = 155;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 0.0;
        b.Armor = [0, 0];
        b.ArmorMax = [0, 0];
        b.ActionPoints = 10;
        b.FatigueRecoveryRate = 20;
        b.Vision = 10;
        b.IsImmuneToBleeding = true;
        b.IsImmuneToPoison = true;
        b.IsAffectedByNight = false;
        b.IsAffectedByInjuries = false;
        b.IsImmuneToDisarm = true;
        b.Reach = 3;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_undead");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_pale_barrow_crows_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.52;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        this.m.Skills.add(::new("scripts/skills/actives/pale_crow_peck"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_barrow_crows_blind"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_relentless"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_nine_lives"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_backstabber"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "pale_barrow_crows",
                BaseBrush = this.m.PaleFlightBrush
            });
        }
        this.m.Skills.removeByID("actives.pale_beast_charge");
        ::PaleSovereign.applySpecies(this,"barrow_crows",[]);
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
            local root = "bust_pale_barrow_crows" + suf;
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
        corpse.PaleSoloFlyerKey <- "pale_barrow_crows";
        return corpse;
    }
});
