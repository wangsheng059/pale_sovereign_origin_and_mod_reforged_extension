// Noble T4 Heavy Flying Rider #8: (135 HP, 145/18 Fat, 90 MSk, 55 RSk, 22 MDef, 100 Bravery, 620 XP,
// 45% Heavy Lance + Tier A pg.rf_spear, T4 royal_gryphon + gryphon_plate_barding)
this.noble_gryphon_knight <- ::inherit("scripts/entity/tactical/human", {
    m = {
        PaleRiderVariant = 0,
        LockedLoadoutRoll = null,
        LockedWeaponSubRoll = null,
        HasLanceLoadout = false
    },

    function getLoadoutRoll()
    {
        if (this.m.LockedLoadoutRoll == null)
            this.m.LockedLoadoutRoll = ::Math.rand(1, 100);
        return this.m.LockedLoadoutRoll;
    }

    function getWeaponSubRoll()
    {
        if (this.m.LockedWeaponSubRoll == null)
            this.m.LockedWeaponSubRoll = ::Math.rand(1, 100);
        return this.m.LockedWeaponSubRoll;
    }

    function equipSlotReplacing( _slot, _item )
    {
        local cur = this.m.Items.getItemAtSlot(_slot);
        if (cur != null)
            this.m.Items.unequip(cur);
        if (_slot == ::Const.ItemSlot.Mainhand && _item.getBlockedSlotType() == ::Const.ItemSlot.Offhand)
        {
            local off = this.m.Items.getItemAtSlot(::Const.ItemSlot.Offhand);
            if (off != null)
                this.m.Items.unequip(off);
        }
        this.m.Items.equip(_item);
    }

    function rollHeavyNamedArmor()
    {
        local script = null;
        if ("Reforged" in ::getroottable() && "ItemTable" in ::Reforged && "NamedArmorNorthern" in ::Reforged.ItemTable)
        {
            script = ::Reforged.ItemTable.NamedArmorNorthern.roll({
                Apply = function( _script, _weight )
                {
                    local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
                    if (conditionMax < 260)
                        return 0.0;
                    return _weight;
                }
            });
        }
        if (script == null)
            script = "scripts/items/armor/named/brown_coat_of_plates_armor";
        return ::new(script);
    }

    function rollHeavyNamedHelmet()
    {
        local script = null;
        if ("Reforged" in ::getroottable() && "ItemTable" in ::Reforged && "NamedHelmetNorthern" in ::Reforged.ItemTable)
        {
            script = ::Reforged.ItemTable.NamedHelmetNorthern.roll({
                Apply = function( _script, _weight )
                {
                    local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
                    if (conditionMax < 265)
                        return 0.0;
                    return _weight;
                }
            });
        }
        if (script == null)
            script = "scripts/items/helmets/named/heraldic_mail_helmet";
        return ::new(script);
    }

    function create()
    {
        this.m.Type = "NobleGryphonKnight" in ::Const.EntityType ? ::Const.EntityType.NobleGryphonKnight : ::Const.EntityType.Knight;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 620;
        this.human.create();
        this.m.Name = "贵族皇家狮鹫骑士";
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
        b.Hitpoints = 135;
        b.Bravery = 100;
        b.Stamina = 145;
        b.MeleeSkill = 90;
        b.RangedSkill = 55;
        b.MeleeDefense = 22;
        b.RangedDefense = 5;
        b.Initiative = 118;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 18;
        b.Vision = 7;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_military");

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        local adorn = this.hasSprite("rf_surcoat_adornment") ? this.getSprite("rf_surcoat_adornment") : this.addSprite("rf_surcoat_adornment");
        if (::doesBrushExist("pale_rider_noble_gryphon_knight_" + vStr))
            adorn.setBrush("pale_rider_noble_gryphon_knight_" + vStr);
        adorn.setHorizontalFlipping(!this.isAlliedWithPlayer());
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_brawny"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_man_of_steel"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_battle_fervor"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exude_confidence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_the_rush_of_battle"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        ::PaleSovereign.applySpecies(this,"",["rf_bulwark", "rf_rebuke"]);
        this.m.Skills.update();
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

        // Heavy armor weight 45..49
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local bodyScript = ::Math.rand(1, 100) <= 50
                ? "scripts/items/armor/rf_brigandine_harness"
                : "scripts/items/armor/rf_breastplate_armor";
            this.m.Items.equip(::new(bodyScript));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            local helmRoll = ::Math.rand(1, 100);
            if (this.m.IsMiniboss || helmRoll <= 60)
            {
                local helm = ::new("scripts/items/helmets/noble_gryphon_helm");
                helm.setVariant(this.m.PaleRiderVariant + 1);
                this.m.Items.equip(helm);
            }
            else if (helmRoll <= 80)
            {
                this.m.Items.equip(::new("scripts/items/helmets/rf_half_closed_sallet_with_mail"));
            }
            else
            {
                this.m.Items.equip(::new("scripts/items/helmets/rf_visored_bascinet"));
            }
        }

        local wRoll = this.getLoadoutRoll();
        local subRoll = this.getWeaponSubRoll();
        if (wRoll <= 45)
        {
            this.m.HasLanceLoadout = true;
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local lance = ::new("scripts/items/weapons/pale_heavy_lance");
                this.m.Items.equip(lance);
                lance.setCondition(lance.getConditionMax());
            }
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
            {
                local sh = ::new("scripts/items/shields/faction_kite_shield");
                sh.setFaction(banner);
                this.m.Items.equip(sh);
            }
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
            {
                local backup = ::Math.rand(1, 100) <= 50
                    ? "scripts/items/weapons/noble_sword"
                    : "scripts/items/weapons/warhammer";
                this.m.Items.addToBag(::new(backup));
            }
            if (!this.m.Skills.hasSkill("perk.shield_expert"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
            this.grantFullSpearTierA();
        }
        else if (wRoll <= 75)
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local twoHand = subRoll <= 55
                    ? "scripts/items/weapons/greatsword"
                    : "scripts/items/weapons/greataxe";
                this.m.Items.equip(::new(twoHand));
            }
            ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this, 4);
            if (!this.m.Skills.hasSkill("perk.reach_advantage"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_reach_advantage"));
        }
        else
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local oneHand = subRoll <= 55
                    ? "scripts/items/weapons/warhammer"
                    : "scripts/items/weapons/noble_sword";
                this.m.Items.equip(::new(oneHand));
            }
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
            {
                local sh = ::new("scripts/items/shields/faction_kite_shield");
                sh.setFaction(banner);
                this.m.Items.equip(sh);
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
        if (!F.isEnabled() || M.isMounted(this) || !("royal_gryphon" in M.Mounts))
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

        local rec = M.newRecord("royal_gryphon", { Source = "enemy", FactoryGiven = true, Champ=M.Enemies.bloodlineFor(this,"noble_gryphon_knight"), TraitChampion=M.Enemies.isActorChampion(this), Variant = this.m.PaleRiderVariant });
        if ("gryphon_plate_barding" in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord("gryphon_plate_barding", { Source = "enemy", Variant = this.m.PaleRiderVariant }));
        }
        local st = M.attach(this, rec, { Unit = "noble_gryphon_knight", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local wRoll = this.getLoadoutRoll();
        local subRoll = this.getWeaponSubRoll();
        local r = ::Math.rand(1, 100);
        if (wRoll <= 45)
        {
            this.m.HasLanceLoadout = true;
            if (r <= 25)
            {
                local nl = ::new("scripts/items/weapons/named/named_pale_heavy_lance");
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, nl);
                nl.setCondition(nl.getConditionMax());
            }
            else if (r <= 50)
            {
                local sh = ::new("scripts/items/" + ::Const.Items.NamedShields[::Math.rand(0, ::Const.Items.NamedShields.len() - 1)]);
                this.equipSlotReplacing(::Const.ItemSlot.Offhand, sh);
            }
            else if (r <= 75)
                this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollHeavyNamedArmor());
            else
                this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollHeavyNamedHelmet());

            this.grantFullSpearTierA();
        }
        else if (wRoll <= 75)
        {
            // 2H greatsword/greataxe build: strictly no shield
            if (r <= 34)
            {
                local nw = subRoll <= 55
                    ? "scripts/items/weapons/named/named_greatsword"
                    : "scripts/items/weapons/named/named_greataxe";
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, ::new(nw));
            }
            else if (r <= 67)
                this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollHeavyNamedArmor());
            else
                this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollHeavyNamedHelmet());
        }
        else
        {
            if (r <= 25)
            {
                local nw = subRoll <= 55
                    ? "scripts/items/weapons/named/named_warhammer"
                    : "scripts/items/weapons/named/named_sword";
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, ::new(nw));
            }
            else if (r <= 50)
            {
                local sh = ::new("scripts/items/" + ::Const.Items.NamedShields[::Math.rand(0, ::Const.Items.NamedShields.len() - 1)]);
                this.equipSlotReplacing(::Const.ItemSlot.Offhand, sh);
            }
            else if (r <= 75)
                this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollHeavyNamedArmor());
            else
                this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollHeavyNamedHelmet());
        }

        if (!this.m.Skills.hasSkill("perk.hold_out"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.human.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
