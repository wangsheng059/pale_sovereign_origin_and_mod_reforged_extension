// Orc T2 Light Flying Rider #2: (170 HP, 130/26 Fat, 72 MSk, 70 RSk, 8 MDef, 5 RDef, 380 XP, T2 wyvern_young + crude_wyvern_barding)
this.orc_sky_raider <- ::inherit("scripts/entity/tactical/actor", {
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
        this.m.Type = "OrcSkyRaider" in ::Const.EntityType ? ::Const.EntityType.OrcSkyRaider : ::Const.EntityType.OrcYoung;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 380;
        this.m.BloodSplatterOffset = ::createVec(0, 0);
        this.m.DecapitateSplatterOffset = ::createVec(20, -20);
        this.m.ConfidentMoraleBrush = "icon_confident_orcs";
        this.actor.create();
        this.m.Name = "兽人翼袭手";
        this.m.Sound[::Const.Sound.ActorEvent.DamageReceived] = [
            "sounds/enemies/orc_hurt_01.wav",
            "sounds/enemies/orc_hurt_02.wav",
            "sounds/enemies/orc_hurt_03.wav"
        ];
        this.m.Sound[::Const.Sound.ActorEvent.Death] = [
            "sounds/enemies/orc_death_01.wav",
            "sounds/enemies/orc_death_02.wav",
            "sounds/enemies/orc_death_03.wav"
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
        this.m.SoundPitch = ::Math.rand(95, 105) * 0.01;
        this.getFlags().add("orc");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/orc_young_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 170;
        b.Bravery = 78;
        b.Stamina = 130;
        b.MeleeSkill = 72;
        b.RangedSkill = 70;
        b.MeleeDefense = 8;
        b.RangedDefense = 5;
        b.Initiative = 122;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 26;
        b.Vision = 7;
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
        body.varySaturation(0.06);
        body.varyColor(0.07, 0.07, 0.07);
        local injury_body = this.addSprite("injury_body");
        injury_body.Visible = false;
        injury_body.setBrush("bust_orc_01_body_injured");
        this.addSprite("armor");
        local trim = this.addSprite("surcoat");
        if (::doesBrushExist("pale_rider_orc_sky_raider_" + vStr))
            trim.setBrush("pale_rider_orc_sky_raider_" + vStr);
        local head = this.addSprite("head");
        head.setBrush("bust_orc_01_head_0" + ::Math.rand(1, 3));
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

        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_throwing"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vigorous_assault"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_dismantle"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_menacing"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_berserk"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
    }

    function assignRandomEquipment()
    {
        local mainItem = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local hasNamedMain = mainItem != null && mainItem.isItemType(::Const.Items.ItemType.Named);

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
        {
            this.m.Items.equip(::new("scripts/items/weapons/greenskins/orc_javelin"));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
        {
            this.m.Items.addToBag(::new("scripts/items/weapons/greenskins/orc_javelin"));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
        {
            if (hasNamedMain)
            {
                this.m.Items.addToBag(::new("scripts/items/weapons/greenskins/orc_javelin"));
            }
            else
            {
                local backup = ::Math.rand(1, 100) <= 60
                    ? "scripts/items/weapons/greenskins/orc_axe"
                    : "scripts/items/weapons/greenskins/orc_cleaver";
                this.m.Items.addToBag(::new(backup));
            }
        }

        // Strict light armor weight 15..20
        local pick = ::Math.rand(1, 3);
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local bodyScript = pick <= 2
                ? "scripts/items/armor/greenskins/orc_berserker_medium_armor"
                : "scripts/items/armor/greenskins/orc_young_medium_armor";
            this.m.Items.equip(::new(bodyScript));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            local headScript = pick == 1
                ? "scripts/items/helmets/greenskins/orc_berserker_helmet"
                : "scripts/items/helmets/greenskins/orc_young_medium_helmet";
            this.m.Items.equip(::new(headScript));
        }
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("wyvern_young" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_archery",
            "scripts/skills/perks/perk_pale_mounted_combat",
            "scripts/skills/perks/perk_pale_iron_hooves"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }
        if (this.m.IsMiniboss && !this.m.Skills.hasSkill("perk.pale_trample"))
        {
            this.m.Skills.add(::new("scripts/skills/perks/perk_pale_trample"));
        }

        local rec = M.newRecord("wyvern_young", { Source = "enemy", FactoryGiven = true, Champ=M.Enemies.bloodlineFor(this,"orc_sky_raider"), TraitChampion=M.Enemies.isActorChampion(this), Variant = this.m.PaleRiderVariant });
        if ("crude_wyvern_barding" in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord("crude_wyvern_barding", { Source = "enemy", Variant = this.m.PaleRiderVariant }));
        }
        local st = M.attach(this, rec, { Unit = "orc_sky_raider", IsEnemyMount = true });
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
                foreach (bagItem in clone this.m.Items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                {
                    if (bagItem != null && !bagItem.isItemType(::Const.Items.ItemType.RangedWeapon))
                    {
                        this.m.Items.removeFromBag(bagItem);
                        break;
                    }
                }
                if (curMain.isItemType(::Const.Items.ItemType.RangedWeapon) && this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                    this.m.Items.addToBag(curMain);
            }
            local namedScript = ::Math.rand(1, 100) <= 50
                ? "scripts/items/weapons/named/named_orc_axe"
                : "scripts/items/weapons/named/named_orc_cleaver";
            this.m.Items.equip(::new(namedScript));
        }

        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isMounted(this))
        {
            if (!this.m.Skills.hasSkill("perk.pale_trample"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_pale_trample"));
        }
        if (!this.m.Skills.hasSkill("perk.crippling_strikes"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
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
            local decal = _tile.spawnDetail("bust_orc_01_body_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            decal.Color = this.getSprite("body").Color;
            decal.Saturation = this.getSprite("body").Saturation;
            decal.Scale = 0.9;
            if (this.m.Items.getAppearance().CorpseArmor != "")
                _tile.spawnDetail(this.m.Items.getAppearance().CorpseArmor, ::Const.Tactical.DetailFlag.Corpse, flip).Scale = 0.9;
            if (_fatalityType != ::Const.FatalityType.Decapitated)
            {
                local headName = this.getSprite("head").HasBrush ? this.getSprite("head").getBrush().Name : "bust_orc_01_head_01";
                local headDead = headName + "_dead";
                if (!::doesBrushExist(headDead))
                {
                    local rawHead = headName.find("bgpu_") == 0 ? headName.slice(5) : headName;
                    headDead = ::doesBrushExist(rawHead + "_dead") ? (rawHead + "_dead") : "bust_orc_01_head_01_dead";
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
        corpse.CorpseName = "兽人翼袭手";
        corpse.Tile = _tile;
        corpse.IsResurrectable = false;
        corpse.IsConsumable = true;
        corpse.Items = this.getItems();
        corpse.IsHeadAttached = _fatalityType != ::Const.FatalityType.Decapitated;
        return corpse;
    }
});
