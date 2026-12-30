// Solo Flyer #8: (Size 5, night hover discount 3, 95 HP, 130/22 Fat, FatigueEffectMult = 1.0, 230 XP, 40% lifesteal + Blood Shriek)
this.vampiric_bat <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_vampiric_bat",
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
        local root = "bust_vampiric_bat" + (v == 0 ? "" : "_v" + v);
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
        this.m.Type = "VampiricBat" in ::Const.EntityType ? ::Const.EntityType.VampiricBat : ::Const.EntityType.Direwolf;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 230;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(-12, -12);
        this.m.DecapitateBloodAmount = 1.0;
        this.actor.create();
        this.m.Name = "吸血巨蝠";
        this.m.SoundPitch = 1.0;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "vampiric_bat");
        }
        this.getFlags().add("giant_bat");
        this.getFlags().add("vampire");
        this.getFlags().add("pale_wild_flyer");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/direwolf_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleFlyerVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 95;
        b.Bravery = 85;
        b.Stamina = 130;
        b.MeleeSkill = 68;
        b.RangedSkill = 55;
        b.MeleeDefense = 16;
        b.RangedDefense = 15;
        b.Initiative = 145;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.Armor = [15, 20];
        b.ArmorMax = [15, 20];
        b.ActionPoints = 10;
        b.FatigueRecoveryRate = 22;
        b.Vision = 9;
        b.IsAffectedByNight = false;
        b.IsImmuneToPoison = true;
        b.IsImmuneToDisarm = true;
        b.Reach = 3;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_beasts");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_vampiric_bat_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.52;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        this.m.Skills.add(::new("scripts/skills/actives/pale_bat_bite"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_bat_blood_shriek"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_relentless"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_bloodlust", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
        }));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_sanguinary", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
            try { o.m.RequiredDamageType = null; } catch (_e) {}
        }));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "vampiric_bat",
                BaseBrush = this.m.PaleFlightBrush
            });
        }
        ::PaleSovereign.applySpecies(this,"vampiric_bat",[]);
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

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");
        if (!this.m.Skills.hasSkill("perk.overwhelm"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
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
            local root = "bust_vampiric_bat" + suf;
            local decal = _tile.spawnDetail(root + "_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Scale = 0.9;
            this.spawnTerrainDropdownEffect(_tile);

            if (_fatalityType == ::Const.FatalityType.Decapitated)
            {
                if (::doesBrushExist("bust_vampiric_bat_head_bloodpool"))
                    _tile.spawnDetail("bust_vampiric_bat_head_bloodpool", ::Const.Tactical.DetailFlag.Corpse, flip);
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
        corpse.PaleSoloFlyerKey <- "vampiric_bat";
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
                    ret.push(::new("scripts/items/misc/vampiric_bat_membrane_item"));
            }
        }
        return ret;
    }
});
