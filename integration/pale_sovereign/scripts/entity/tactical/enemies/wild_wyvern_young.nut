// Solo Flyer #1: (Size 7, 340 HP, 145/24 Fat, 360 XP)
this.wild_wyvern_young <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleFlyerVariant = 0,
        PaleFlightBrush = "bust_wild_wyvern_young",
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
        local root = "bust_wild_wyvern_young" + (v == 0 ? "" : "_v" + v);
        this.m.PaleFlightBrush = root;
        this.m.Items.getAppearance().Body = root;
        if (this.hasSprite("body"))
            this.getSprite("body").setBrush(root);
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
        this.m.Type = "WildWyvernYoung" in ::Const.EntityType ? ::Const.EntityType.WildWyvernYoung : ::Const.EntityType.Lindwurm;
        this.m.BloodType = ::Const.BloodType.Green;
        this.m.XP = ::Elemental.enabled() ? ::Const.Tactical.Actor.WildWyvernYoung.XP : 360;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(-20, -20);
        this.m.DecapitateBloodAmount = 1.25;
        this.actor.create();
        this.m.Name = "野生双足飞龙幼龙";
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
        this.m.SoundPitch = 1.25;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "Visuals" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.Visuals.applySpeciesVoices(this, "wyvern_young");
        }
        this.getFlags().add("wyvern");
        this.getFlags().add("pale_wild_flyer");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/direwolf_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleFlyerVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = ::Const.Tactical.Actor.WildWyvernYoung.Hitpoints;
        b.Bravery = 80;
        b.Stamina = 145;
        b.MeleeSkill = 70;
        b.RangedSkill = 62;
        b.MeleeDefense = 11;
        b.RangedDefense = 5;
        b.Initiative = 125;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.Armor = ::Elemental.enabled() ? clone ::Const.Tactical.Actor.WildWyvernYoung.Armor : [80, 110];
        b.ArmorMax = ::Elemental.enabled() ? clone ::Const.Tactical.Actor.WildWyvernYoung.Armor : [80, 110];
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 24;
        b.Vision = 8;
        b.IsImmuneToPoison = true;
        b.IsImmuneToDisarm = true;
        b.Reach = 7;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        this.addSprite("socket").setBrush("bust_base_beasts");
        local body = this.addSprite("body");
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_wild_wyvern_young_injured");
        local body_blood = this.addSprite("body_blood");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.65;

        this.applyFlyerVariant(this.m.PaleFlyerVariant);

        local bite = ::new("scripts/skills/actives/pale_wyvern_bite");
        bite.setAdult(false);
        this.m.Skills.add(bite);

        local tail = ::new("scripts/skills/actives/pale_wyvern_tail_sting");
        tail.setAdult(false);
        this.m.Skills.add(tail);

        local spit = ::new("scripts/skills/actives/pale_wyvern_spit");
        spit.setAdult(false);
        this.m.Skills.add(spit);

        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::Reforged.new("scripts/skills/perks/perk_rf_dismantle", function(o) {
            try { o.m.RequiredWeaponType = null; } catch (_e) {}
            try { o.m.RequiredDamageType = null; } catch (_e) {}
        }));

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.setupSoloFlyer(this, {
                SoloKey = "wild_wyvern_young",
                BaseBrush = this.m.PaleFlightBrush
            });
        }
        ::PaleSovereign.applySpecies(this,"wyvern_scales",["steel_brow", "overwhelm", "relentless", "rf_skirmisher"]);
        this.m.Skills.update();
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile != null)
        {
            local flip = ::Math.rand(0, 100) < 50;
            local suf = this.m.PaleFlyerVariant == 0 ? "" : "_v" + this.m.PaleFlyerVariant;
            local root = "bust_wild_wyvern_young" + suf;
            local decal = _tile.spawnDetail(root + "_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Scale = 0.9;
            this.spawnTerrainDropdownEffect(_tile);

            if (_fatalityType == ::Const.FatalityType.Decapitated)
            {
                if (::doesBrushExist("bust_wild_wyvern_young_head_bloodpool"))
                    _tile.spawnDetail("bust_wild_wyvern_young_head_bloodpool", ::Const.Tactical.DetailFlag.Corpse, flip);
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
        corpse.PaleSoloFlyerKey <- "wild_wyvern_young";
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
                if (::Math.rand(1, 100) <= 30)
                    ret.push(::new("scripts/items/misc/wyvern_scales_item"));
                if (::Math.rand(1, 100) <= 20)
                    ret.push(::new("scripts/items/misc/wyvern_venom_gland_item"));
            }
        }
        return ret;
    }
});
