// Orc Backline Caster #1: (105 HP, 115/15 Fat, 55 MSk, 70 RSk [75 Champ], 350 XP, 3 shaman spells + 6-tile +5 Resolve aura)
this.orc_shaman <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleRiderVariant = 0
    },

    function setAppearance()
    {
        if (this.m.Items != null)
        {
            this.m.Items.updateAppearance();
        }
    }

    function create()
    {
        this.m.Type = "OrcShaman" in ::Const.EntityType ? ::Const.EntityType.OrcShaman : ::Const.EntityType.OrcYoung;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 350;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(20, -20);
        this.m.ConfidentMoraleBrush = "icon_confident_orcs";
        this.actor.create();
        this.m.Name = "兽人萨满";
        this.m.Sound[::Const.Sound.ActorEvent.DamageReceived] = [
            "sounds/enemies/orc_hurt_01.wav",
            "sounds/enemies/orc_hurt_02.wav",
            "sounds/enemies/orc_hurt_03.wav",
            "sounds/enemies/orc_hurt_04.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Death] = [
            "sounds/enemies/orc_death_01.wav",
            "sounds/enemies/orc_death_02.wav",
            "sounds/enemies/orc_death_03.wav",
            "sounds/enemies/orc_death_04.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Flee] = [
            "sounds/enemies/orc_flee_01.wav",
            "sounds/enemies/orc_flee_02.wav",
            "sounds/enemies/orc_flee_03.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Idle] = [
            "sounds/enemies/orc_idle_01.wav",
            "sounds/enemies/orc_idle_02.wav",
            "sounds/enemies/orc_idle_03.wav",
            "sounds/enemies/orc_idle_04.wav"
        ];
        this.m.SoundPitch = ::Math.rand(90, 100) * 0.01;
        this.getFlags().add("orc");
        this.getFlags().add("greenskin");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_shaman_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 105;
        b.Bravery = 65;
        b.Stamina = 115;
        b.MeleeSkill = 55;
        b.RangedSkill = 70;
        b.MeleeDefense = 0;
        b.RangedDefense = 0;
        b.Initiative = 110;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 15;
        b.Vision = 8;
        b.TargetAttractionMult = 2.2;
        b.IsAffectedByNight = false;
        b.Reach = ::Reforged.Reach.Default.Orc;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        this.m.Items.getAppearance().Body = "bust_orc_01_body";
        this.addSprite("socket").setBrush("bust_base_orcs");
        local body = this.addSprite("body");
        body.setBrush("bust_orc_01_body");
        body.varySaturation(0.08);
        body.varyColor(0.07, 0.07, 0.07);
        local injury_body = this.addSprite("injury_body");
        injury_body.Visible = false;
        injury_body.setBrush("bust_orc_01_body_injured");
        this.addSprite("armor");
        local head = this.addSprite("head");
        head.setBrush("bust_orc_shaman_head_" + vStr);
        head.Saturation = body.Saturation;
        head.Color = body.Color;
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_orc_01_head_injured");
        this.addSprite("helmet");
        local body_blood = this.addSprite("body_blood");
        body_blood.setBrush("bust_orc_01_body_bloodied");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.55;

        this.setAppearance();
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/special/double_grip"));
        this.m.Skills.add(::new("scripts/skills/actives/hand_to_hand_orc"));
        if (::Const.DLC.Unhold)
        {
            this.m.Skills.add(::new("scripts/skills/actives/wake_ally_skill"));
        }
        this.m.Skills.add(::new("scripts/skills/effects/captain_effect"));
        this.m.Skills.add(::new("scripts/skills/racial/rf_orc_racial"));
        this.m.Skills.add(::new("scripts/skills/racial/orc_shaman_racial"));

        this.m.Skills.add(::new("scripts/skills/actives/orc_shaman_ere_we_go"));
        this.m.Skills.add(::new("scripts/skills/actives/orc_shaman_skull_crack"));
        this.m.Skills.add(::new("scripts/skills/actives/orc_shaman_totem_gaze"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_anticipation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_menacing"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_survival_instinct"));
        ::PaleSovereign.applySpecies(this,"",["footwork", "steel_brow", "fortified_mind"]);
        this.m.Skills.update();
    }

    function assignRandomEquipment()
    {
        local v = this.m.PaleRiderVariant + 1;
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
        {
            local staff = ::new("scripts/items/weapons/orc_shaman_staff");
            staff.setVariant(v);
            this.m.Items.equip(staff);
        }
        else if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
        {
            local staff = ::new("scripts/items/weapons/orc_shaman_staff");
            staff.setVariant(v);
            this.m.Items.addToBag(staff);
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local robe = ::new("scripts/items/armor/orc_shaman_robe");
            robe.setVariant(v);
            this.m.Items.equip(robe);
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            local crown = ::new("scripts/items/helmets/orc_shaman_crown");
            crown.setVariant(v);
            this.m.Items.equip(crown);
        }
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss_greenskins");
        this.m.BaseProperties.RangedSkill = 75;
        this.m.BaseProperties.Bravery += 10;

        local curMain = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain == null || !curMain.isItemType(::Const.Items.ItemType.Named))
        {
            if (curMain != null)
            {
                this.m.Items.unequip(curMain);
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                    this.m.Items.addToBag(curMain);
            }
            local namedScript = ::Math.rand(1, 100) <= 50
                ? "scripts/items/weapons/named/named_orc_axe"
                : "scripts/items/weapons/named/named_orc_cleaver";
            this.m.Items.equip(::new(namedScript));
        }

        if (!this.m.Skills.hasSkill("perk.nine_lives"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_nine_lives"));
        this.m.Skills.update();
        return true;
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        local flip = ::Math.rand(1, 100) < 50;
        if (_tile != null)
        {
            this.m.IsCorpseFlipped = flip;
            this.spawnBloodPool(_tile, 1);
            local decal = _tile.spawnDetail("bust_orc_01_body_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Color = this.getSprite("body").Color;
            decal.Saturation = this.getSprite("body").Saturation;
            decal.Scale = 0.9;
            decal.setBrightness(0.9);

            if (this.m.Items.getAppearance().CorpseArmor != "")
            {
                local ad = _tile.spawnDetail(this.m.Items.getAppearance().CorpseArmor, ::Const.Tactical.DetailFlag.Corpse, flip);
                ad.Scale = 0.9;
                ad.setBrightness(0.9);
            }

            if (_fatalityType != ::Const.FatalityType.Decapitated)
            {
                local vStr = "0" + (this.m.PaleRiderVariant + 1);
                local headBrush = "bust_orc_shaman_head_" + vStr + "_dead";
                if (!::doesBrushExist(headBrush))
                    headBrush = "bust_orc_01_head_01_dead";
                local hd = _tile.spawnDetail(headBrush, ::Const.Tactical.DetailFlag.Corpse, flip);
                hd.Color = this.getSprite("head").Color;
                hd.Saturation = this.getSprite("head").Saturation;
                hd.Scale = 0.9;
                hd.setBrightness(0.9);

                if (this.m.Items.getAppearance().HelmetCorpse != "")
                {
                    local hmd = _tile.spawnDetail(this.m.Items.getAppearance().HelmetCorpse, ::Const.Tactical.DetailFlag.Corpse, flip);
                    hmd.Scale = 0.9;
                    hmd.setBrightness(0.9);
                }
            }

            if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Arrow)
            {
                local bodyCorpse = this.m.Items.getAppearance().CorpseArmor;
                if (bodyCorpse != "" && ::doesBrushExist(bodyCorpse + "_arrows"))
                    _tile.spawnDetail(bodyCorpse + "_arrows", ::Const.Tactical.DetailFlag.Corpse, flip).Scale = 0.9;
            }
            else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Javelin)
            {
                local bodyCorpse = this.m.Items.getAppearance().CorpseArmor;
                if (bodyCorpse != "" && ::doesBrushExist(bodyCorpse + "_javelin"))
                    _tile.spawnDetail(bodyCorpse + "_javelin", ::Const.Tactical.DetailFlag.Corpse, flip).Scale = 0.9;
            }

            this.spawnTerrainDropdownEffect(_tile);
            local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
            _tile.Properties.set("Corpse", corpse);
            ::Tactical.Entities.addCorpse(_tile);
        }

        this.getItems().dropAll(_tile, _killer, flip);
        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }

    function generateCorpse( _tile, _fatalityType, _killer )
    {
        local corpse = clone ::Const.Corpse;
        corpse.CorpseName = "兽人萨满";
        corpse.Tile = _tile;
        corpse.IsResurrectable = false;
        corpse.IsConsumable = true;
        corpse.Items = this.getItems();
        corpse.IsHeadAttached = _fatalityType != ::Const.FatalityType.Decapitated;
        return corpse;
    }
});
