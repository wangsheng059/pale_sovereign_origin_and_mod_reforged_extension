// Noble T3 Medium-Armor Poise Flying Rider #7: (100 HP, 130/15 Fat, 82 MSk, 50 RSk, 18 MDef, 460 XP,
// armor weight 33..35 for full Poise, 55% Heavy/War Lance + Tier A pg.rf_spear, T3 royal_pegasus + mail_barding/linen_caparison)
this.noble_pegasus_knight <- ::inherit("scripts/entity/tactical/human", {
    m = {
        PaleRiderVariant = 0,
        LockedLoadoutRoll = null,
        LockedMeleeKind = null,
        HasLanceLoadout = false
    },

    function getLoadoutRoll()
    {
        if (this.m.LockedLoadoutRoll == null)
            this.m.LockedLoadoutRoll = ::Math.rand(1, 100);
        return this.m.LockedLoadoutRoll;
    }

    function getMeleeKind()
    {
        if (this.m.LockedMeleeKind == null)
        {
            this.m.LockedMeleeKind = ::MSU.Class.WeightedContainer([
                [2, "sword"],
                [2, "mace"],
                [1, "hammer"]
            ]).roll();
        }
        return this.m.LockedMeleeKind;
    }

    function equipSlotReplacing( _slot, _item )
    {
        local cur = this.m.Items.getItemAtSlot(_slot);
        if (cur != null)
            this.m.Items.unequip(cur);
        this.m.Items.equip(_item);
    }

    function rollPoiseNamedArmor()
    {
        local script = null;
        if ("Reforged" in ::getroottable() && "ItemTable" in ::Reforged && "NamedArmorNorthern" in ::Reforged.ItemTable)
        {
            script = ::Reforged.ItemTable.NamedArmorNorthern.roll({
                Apply = function( _script, _weight )
                {
                    local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
                    if (conditionMax < 160 || conditionMax > 245)
                        return 0.0;
                    return _weight;
                }
            });
        }
        if (script == null)
            script = "scripts/items/armor/named/heraldic_mail_armor";
        local item = ::new(script);
        if (-item.getStaminaModifier() > 24)
            item = ::new("scripts/items/armor/named/named_noble_mail_armor");
        return item;
    }

    function rollPoiseNamedHelmet()
    {
        local script = null;
        if ("Reforged" in ::getroottable() && "ItemTable" in ::Reforged && "NamedHelmetNorthern" in ::Reforged.ItemTable)
        {
            script = ::Reforged.ItemTable.NamedHelmetNorthern.roll({
                Apply = function( _script, _weight )
                {
                    local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
                    if (conditionMax < 140 || conditionMax > 230)
                        return 0.0;
                    return _weight;
                }
            });
        }
        if (script == null)
            script = "scripts/items/helmets/named/golden_feathers_helmet";
        local item = ::new(script);
        if (-item.getStaminaModifier() > 15)
            item = ::new("scripts/items/helmets/named/wolf_helmet");
        return item;
    }

    function ensurePoiseArmorBudget()
    {
        local body = this.m.Items.getItemAtSlot(::Const.ItemSlot.Body);
        local head = this.m.Items.getItemAtSlot(::Const.ItemSlot.Head);
        if (body == null || head == null)
            return;
        local totalFat = (-body.getStaminaModifier()) + (-head.getStaminaModifier());
        if (totalFat <= 35)
            return;
        if (!head.isItemType(::Const.Items.ItemType.Named))
        {
            local bFat = -body.getStaminaModifier();
            local hScript = (bFat + 10 <= 35) ? "scripts/items/helmets/rf_half_closed_sallet" : "scripts/items/helmets/sallet_helmet";
            this.equipSlotReplacing(::Const.ItemSlot.Head, ::new(hScript));
        }
        else if (!body.isItemType(::Const.Items.ItemType.Named))
        {
            local hFat = -head.getStaminaModifier();
            local aScript = (hFat + 21 <= 35) ? "scripts/items/armor/rf_brigandine_shirt" : "scripts/items/armor/noble_mail_armor";
            this.equipSlotReplacing(::Const.ItemSlot.Body, ::new(aScript));
        }
    }

    function create()
    {
        this.m.Type = "NoblePegasusKnight" in ::Const.EntityType ? ::Const.EntityType.NoblePegasusKnight : ::Const.EntityType.Footman;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 460;
        this.human.create();
        this.m.Name = "贵族飞马骑士";
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.Military;
        this.m.HairColors = ::Const.HairColors.Old;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_melee_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 100;
        b.Bravery = 85;
        b.Stamina = 130;
        b.MeleeSkill = 82;
        b.RangedSkill = 50;
        b.MeleeDefense = 18;
        b.RangedDefense = 10;
        b.Initiative = 118;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 15;
        b.Vision = 7;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_military");

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        local adorn = this.hasSprite("rf_surcoat_adornment") ? this.getSprite("rf_surcoat_adornment") : this.addSprite("rf_surcoat_adornment");
        if (::doesBrushExist("pale_rider_noble_pegasus_knight_" + vStr))
            adorn.setBrush("pale_rider_noble_pegasus_knight_" + vStr);
        adorn.setHorizontalFlipping(!this.isAlliedWithPlayer());
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_poise"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_finesse"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_battle_fervor"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_en_garde"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_tempo"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_the_rush_of_battle"));
    }

    function grantFullSpearTierA()
    {
        foreach (p in [
            "scripts/skills/perks/perk_rf_through_the_gaps",
            "scripts/skills/perks/perk_mastery_spear",
            "scripts/skills/perks/perk_rf_king_of_all_weapons"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }
    }

    function assignRandomEquipment()
    {
        local banner = (!::Tactical.isActive() || ::Tactical.State.isScenarioMode()) ? 3 : ::World.FactionManager.getFaction(this.getFaction()).getBanner();
        this.m.Surcoat = banner;
        this.getSprite("surcoat").setBrush("surcoat_" + (banner < 10 ? "0" + banner : banner));

        // Paired medium armor + helmet keeping total armor weight 33..35 for full Reforged Poise
        local armorPick = ::Math.rand(1, 100);
        if (armorPick <= 50)
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
                this.m.Items.equip(::new("scripts/items/armor/rf_breastplate")); // -24
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            {
                local helm = ::new("scripts/items/helmets/noble_pegasus_winged_helm"); // -11 => 35
                helm.setVariant(this.m.PaleRiderVariant + 1);
                this.m.Items.equip(helm);
            }
        }
        else if (armorPick <= 75)
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
                this.m.Items.equip(::new("scripts/items/armor/rf_breastplate")); // -24
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
                this.m.Items.equip(::new("scripts/items/helmets/rf_half_closed_sallet")); // -10 => 34
        }
        else
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
                this.m.Items.equip(::new("scripts/items/armor/rf_brigandine_shirt")); // -21
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
                this.m.Items.equip(::new("scripts/items/helmets/rf_conical_billed_helmet")); // -12 => 33
        }

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
        {
            local sh = ::new("scripts/items/shields/faction_heater_shield");
            sh.setFaction(banner);
            this.m.Items.equip(sh);
        }
        this.ensurePoiseArmorBudget();

        local lRoll = this.getLoadoutRoll();
        if (lRoll <= 55)
        {
            this.m.HasLanceLoadout = true;
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local lanceScript = this.m.IsMiniboss
                    ? "scripts/items/weapons/pale_heavy_lance"
                    : (::Math.rand(1, 100) <= 60 ? "scripts/items/weapons/pale_heavy_lance" : "scripts/items/weapons/pale_war_lance");
                local lance = ::new(lanceScript);
                this.m.Items.equip(lance);
                lance.setCondition(lance.getConditionMax());
            }
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
            {
                local backup = ::Math.rand(1, 100) <= 60
                    ? "scripts/items/weapons/noble_sword"
                    : "scripts/items/weapons/winged_mace";
                this.m.Items.addToBag(::new(backup));
            }
            this.grantFullSpearTierA();
        }
        else
        {
            local mKind = this.getMeleeKind();
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local wScript = mKind == "sword"
                    ? "scripts/items/weapons/noble_sword"
                    : (mKind == "mace" ? "scripts/items/weapons/winged_mace" : "scripts/items/weapons/warhammer");
                this.m.Items.equip(::new(wScript));
            }
            ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this, 4);
            if (!this.m.Skills.hasSkill("perk.shield_expert"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
        }
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("royal_pegasus" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_combat",
            "scripts/skills/perks/perk_pale_iron_hooves",
            "scripts/skills/perks/perk_pale_trample",
            "scripts/skills/perks/perk_pale_wheel_about"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }

        local rec = M.newRecord("royal_pegasus", { Source = "enemy", FactoryGiven = true, Champ=M.Enemies.bloodlineFor(this,"noble_pegasus_knight"), TraitChampion=M.Enemies.isActorChampion(this), Variant = this.m.PaleRiderVariant });
        local barding = (this.m.HasLanceLoadout && ::Math.rand(1, 100) <= 50) ? "linen_caparison" : "mail_barding";
        if (barding in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord(barding, { Source = "enemy" }));
        }
        local st = M.attach(this, rec, { Unit = "noble_pegasus_knight", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local lRoll = this.getLoadoutRoll();
        if (lRoll <= 55)
            this.m.HasLanceLoadout = true;

        local r = ::Math.rand(1, 100);
        if (r <= 30)
        {
            if (lRoll <= 55)
            {
                local nl = ::new("scripts/items/weapons/named/named_pale_heavy_lance");
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, nl);
                nl.setCondition(nl.getConditionMax());
            }
            else
            {
                local mKind = this.getMeleeKind();
                local nwScript = mKind == "sword"
                    ? "scripts/items/weapons/named/named_sword"
                    : (mKind == "mace" ? "scripts/items/weapons/named/named_mace" : "scripts/items/weapons/named/named_warhammer");
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, ::new(nwScript));
            }
        }
        else if (r <= 55)
        {
            local sh = ::new("scripts/items/" + ::Const.Items.NamedShields[::Math.rand(0, ::Const.Items.NamedShields.len() - 1)]);
            this.equipSlotReplacing(::Const.ItemSlot.Offhand, sh);
        }
        else if (r <= 78)
        {
            this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollPoiseNamedArmor());
            this.ensurePoiseArmorBudget();
        }
        else
        {
            this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollPoiseNamedHelmet());
            this.ensurePoiseArmorBudget();
        }

        if (lRoll <= 55)
        {
            local main = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
            if (main != null && !main.isItemType(::Const.Items.ItemType.Named) && main.getID() != "weapon.pale_heavy_lance")
            {
                local hl = ::new("scripts/items/weapons/pale_heavy_lance");
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, hl);
                hl.setCondition(hl.getConditionMax());
            }
            this.grantFullSpearTierA();
        }

        if (!this.m.Skills.hasSkill("perk.killing_frenzy"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.human.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
