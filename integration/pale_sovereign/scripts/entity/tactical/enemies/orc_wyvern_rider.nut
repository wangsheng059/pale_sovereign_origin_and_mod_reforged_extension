// Orc T3 Medium-Armor Flying Rider #3: (230 HP, 150/30 Fat, 80 MSk, 72 RSk, 12 MDef, 5 RDef, 580 XP, exact 35 armor weight for Poise, T3 wyvern_tamed + crude_wyvern_barding)
this.orc_wyvern_rider <- ::inherit("scripts/entity/tactical/actor", {
    m = {
        PaleRiderVariant = 0,
        UseAxe = null
    },

    function grantOrcMeleeMastery( _useAxe )
    {
        local removeID = _useAxe ? "perk.mastery.cleaver" : "perk.mastery.axe";
        if (this.m.Skills.hasSkill(removeID))
            this.m.Skills.removeByID(removeID);
        local perkID = _useAxe ? "perk.mastery.axe" : "perk.mastery.cleaver";
        local perkScript = _useAxe ? "scripts/skills/perks/perk_mastery_axe" : "scripts/skills/perks/perk_mastery_cleaver";
        if (!this.m.Skills.hasSkill(perkID))
            this.m.Skills.add(::new(perkScript));
    }

    function setAppearance()
    {
        if (this.m.Items != null)
        {
            this.m.Items.updateAppearance();
        }
    }

    function create()
    {
        this.m.Type = "OrcWyvernRider" in ::Const.EntityType ? ::Const.EntityType.OrcWyvernRider : ::Const.EntityType.OrcWarrior;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 580;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(20, -20);
        this.m.ConfidentMoraleBrush = "icon_confident_orcs";
        this.actor.create();
        this.m.Name = "兽人飞龙骑手";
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
            "sounds/enemies/orc_flee_02.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Idle] = [
            "sounds/enemies/orc_idle_01.wav",
            "sounds/enemies/orc_idle_02.wav",
            "sounds/enemies/orc_idle_03.wav"
        ];
        this.m.SoundPitch = ::Math.rand(88, 98) * 0.01;
        this.getFlags().add("orc");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/orc_warrior_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 230;
        b.Bravery = 95;
        b.Stamina = 150;
        b.MeleeSkill = 80;
        b.RangedSkill = 72;
        b.MeleeDefense = 12;
        b.RangedDefense = 5;
        b.Initiative = 122;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 30;
        b.Vision = 7;
        b.Reach = ::Reforged.Reach.Default.Orc;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        this.m.Items.getAppearance().Body = "bust_orc_03_body";
        this.addSprite("socket").setBrush("bust_base_orcs");
        local body = this.addSprite("body");
        body.setBrush("bust_orc_03_body");
        body.varyColor(0.08, 0.08, 0.08);
        local injury_body = this.addSprite("injury_body");
        injury_body.Visible = false;
        injury_body.setBrush("bust_orc_03_body_injured");
        this.addSprite("armor");
        local trim = this.addSprite("surcoat");
        if (::doesBrushExist("pale_rider_orc_wyvern_rider_" + vStr))
            trim.setBrush("pale_rider_orc_wyvern_rider_" + vStr);
        local head = this.addSprite("head");
        head.setBrush("bust_orc_03_head_0" + ::Math.rand(1, 3));
        head.Saturation = body.Saturation;
        head.Color = body.Color;
        local injury = this.addSprite("injury");
        injury.Visible = false;
        injury.setBrush("bust_orc_03_head_injured");
        this.addSprite("helmet");
        local body_blood = this.addSprite("body_blood");
        body_blood.setBrush("bust_orc_03_body_bloodied");
        body_blood.Visible = false;
        this.addDefaultStatusSprites();
        this.getSprite("status_rooted").Scale = 0.60;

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

        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_poise"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_throwing"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_opportunist"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_battering_ram"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_menacing"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_berserk"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fearsome"));
    }

    function assignRandomEquipment()
    {
        if (this.m.UseAxe == null)
            this.m.UseAxe = ::Math.rand(1, 100) <= 50;
        local useAxe = this.m.UseAxe;
        local mainItem = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mainItem == null)
        {
            mainItem = ::new("scripts/items/weapons/wyvern_bone_javelin");
            this.m.Items.equip(mainItem);
        }

        local hasNamedMain = mainItem != null && mainItem.isItemType(::Const.Items.ItemType.Named);
        local hasNamedMeleeMain = hasNamedMain && !mainItem.isItemType(::Const.Items.ItemType.RangedWeapon);
        local targetMeleeInBag = hasNamedMeleeMain ? 0 : 1;
        local targetJavInBag = hasNamedMeleeMain ? 2 : 1;

        local meleeInBag = 0;
        local javInBag = 0;
        foreach (bagItem in this.m.Items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bagItem == null)
                continue;
            if (bagItem.isItemType(::Const.Items.ItemType.RangedWeapon))
                javInBag += 1;
            else
                meleeInBag += 1;
        }

        local meleeScript = useAxe ? "scripts/items/weapons/greenskins/orc_axe" : "scripts/items/weapons/greenskins/orc_cleaver";
        while (meleeInBag < targetMeleeInBag && this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
        {
            this.m.Items.addToBag(::new(meleeScript));
            meleeInBag += 1;
        }
        while (javInBag < targetJavInBag && this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
        {
            this.m.Items.addToBag(::new("scripts/items/weapons/wyvern_bone_javelin"));
            javInBag += 1;
        }
        this.grantOrcMeleeMastery(useAxe);

        // Exact 35 total armor weight (-22 + -13) for full Reforged Poise bonus
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            this.m.Items.equip(::new("scripts/items/armor/greenskins/orc_warrior_light_armor"));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            this.m.Items.equip(::new("scripts/items/helmets/greenskins/orc_warrior_light_helmet"));
        }
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("wyvern_tamed" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_combat",
            "scripts/skills/perks/perk_pale_mounted_archery",
            "scripts/skills/perks/perk_pale_iron_hooves",
            "scripts/skills/perks/perk_pale_trample"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }

        local rec = M.newRecord("wyvern_tamed", { Source = "enemy", FactoryGiven = true, Champ=M.Enemies.bloodlineFor(this,"orc_wyvern_rider"), TraitChampion=M.Enemies.isActorChampion(this), Variant = this.m.PaleRiderVariant });
        if ("crude_wyvern_barding" in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord("crude_wyvern_barding", { Source = "enemy", Variant = this.m.PaleRiderVariant }));
        }
        local st = M.attach(this, rec, { Unit = "orc_wyvern_rider", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss_greenskins");

        local curMain = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain == null || !curMain.isItemType(::Const.Items.ItemType.Named))
        {
            if (curMain != null)
            {
                this.m.Items.unequip(curMain);
            }
            foreach (bagItem in clone this.m.Items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
            {
                if (bagItem != null && !bagItem.isItemType(::Const.Items.ItemType.Named))
                {
                    this.m.Items.removeFromBag(bagItem);
                }
            }

            // 1/3 named_orc_axe, 1/3 named_orc_cleaver, 1/3 named_wyvern_bone_javelin
            local roll = ::Math.rand(1, 3);
            local namedScript = "";
            if (roll == 1)
            {
                this.m.UseAxe = true;
                namedScript = "scripts/items/weapons/named/named_orc_axe";
            }
            else if (roll == 2)
            {
                this.m.UseAxe = false;
                namedScript = "scripts/items/weapons/named/named_orc_cleaver";
            }
            else
            {
                if (this.m.UseAxe == null)
                    this.m.UseAxe = ::Math.rand(1, 100) <= 50;
                namedScript = "scripts/items/weapons/named/named_wyvern_bone_javelin";
            }

            this.m.Items.equip(::new(namedScript));

            if (roll == 3)
            {
                local meleeBackup = this.m.UseAxe
                    ? "scripts/items/weapons/greenskins/orc_axe"
                    : "scripts/items/weapons/greenskins/orc_cleaver";
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                    this.m.Items.addToBag(::new(meleeBackup));
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                    this.m.Items.addToBag(::new("scripts/items/weapons/wyvern_bone_javelin"));
            }
            else
            {
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                    this.m.Items.addToBag(::new("scripts/items/weapons/wyvern_bone_javelin"));
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                    this.m.Items.addToBag(::new("scripts/items/weapons/wyvern_bone_javelin"));
            }
        }
        else if (this.m.UseAxe == null)
        {
            this.m.UseAxe = ::Math.rand(1, 100) <= 50;
        }
        this.grantOrcMeleeMastery(this.m.UseAxe);

        if (!this.m.Skills.hasSkill("perk.killing_frenzy"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        if (!this.m.Skills.hasSkill("perk.stalwart"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_stalwart"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.actor.onSpawned();
        this.attachFlightMountIfNeeded();
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        local flip = ::Math.rand(1, 100) < 50;
        if (_tile != null)
        {
            this.m.IsCorpseFlipped = flip;
            this.spawnBloodPool(_tile, 1);
            local decal = _tile.spawnDetail("bust_orc_03_body_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Color = this.getSprite("body").Color;
            decal.Saturation = this.getSprite("body").Saturation;
            decal.Scale = 0.9;
            if (this.m.Items.getAppearance().CorpseArmor != "")
                _tile.spawnDetail(this.m.Items.getAppearance().CorpseArmor, ::Const.Tactical.DetailFlag.Corpse, flip).Scale = 0.9;
            if (_fatalityType != ::Const.FatalityType.Decapitated)
            {
                local headName = this.getSprite("head").HasBrush ? this.getSprite("head").getBrush().Name : "bust_orc_03_head_01";
                local headDead = headName + "_dead";
                if (!::doesBrushExist(headDead))
                {
                    local rawHead = headName.find("bgpu_") == 0 ? headName.slice(5) : headName;
                    headDead = ::doesBrushExist(rawHead + "_dead") ? (rawHead + "_dead") : "bust_orc_03_head_01_dead";
                }
                local hd = _tile.spawnDetail(headDead, ::Const.Tactical.DetailFlag.Corpse, flip);
                if (hd != null)
                {
                    hd.Color = this.getSprite("head").Color;
                    hd.Saturation = this.getSprite("head").Saturation;
                    hd.Scale = 0.9;
                }
                if (this.m.Items.getAppearance().HelmetCorpse != "")
                    _tile.spawnDetail(this.m.Items.getAppearance().HelmetCorpse, ::Const.Tactical.DetailFlag.Corpse, flip).Scale = 0.9;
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
        corpse.CorpseName = "兽人飞龙骑手";
        corpse.Tile = _tile;
        corpse.IsResurrectable = false;
        corpse.IsConsumable = true;
        corpse.Items = this.getItems();
        corpse.IsHeadAttached = _fatalityType != ::Const.FatalityType.Decapitated;
        return corpse;
    }
});
