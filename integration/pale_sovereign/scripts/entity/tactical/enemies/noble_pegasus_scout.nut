// Noble T2 Light Flying Rider #6: (80 HP, 115/15 Fat, 76 MSk, 68 RSk, 15 MDef, 340 XP, 30% War Lance + Tier C [Champ Heavy Lance + Tier A], T2 pegasus + linen_caparison)
this.noble_pegasus_scout <- ::inherit("scripts/entity/tactical/human", {
    m = {
        PaleRiderVariant = 0,
        LockedLoadoutRoll = null,
        HasLanceLoadout = false
    },

    function getLoadoutRoll()
    {
        if (this.m.LockedLoadoutRoll == null)
            this.m.LockedLoadoutRoll = ::Math.rand(1, 100);
        return this.m.LockedLoadoutRoll;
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

    function rollLightNamedArmor()
    {
        local script = null;
        if ("Reforged" in ::getroottable() && "ItemTable" in ::Reforged && "NamedArmorNorthern" in ::Reforged.ItemTable)
        {
            script = ::Reforged.ItemTable.NamedArmorNorthern.roll({
                Apply = function( _script, _weight )
                {
                    local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
                    if (conditionMax > 165)
                        return 0.0;
                    return _weight;
                }
            });
        }
        if (script == null)
            script = "scripts/items/armor/named/named_noble_mail_armor";
        return ::new(script);
    }

    function rollLightNamedHelmet()
    {
        local script = null;
        if ("Reforged" in ::getroottable() && "ItemTable" in ::Reforged && "NamedHelmetNorthern" in ::Reforged.ItemTable)
        {
            script = ::Reforged.ItemTable.NamedHelmetNorthern.roll({
                Apply = function( _script, _weight )
                {
                    local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
                    if (conditionMax > 145)
                        return 0.0;
                    return _weight;
                }
            });
        }
        if (script == null)
            script = "scripts/items/helmets/named/sallet_green_helmet";
        return ::new(script);
    }

    function create()
    {
        this.m.Type = "NoblePegasusScout" in ::Const.EntityType ? ::Const.EntityType.NoblePegasusScout : ::Const.EntityType.Footman;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 340;
        this.human.create();
        this.m.Name = "贵族飞马斥候";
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
        b.Hitpoints = 80;
        b.Bravery = 65;
        b.Stamina = 115;
        b.MeleeSkill = 76;
        b.RangedSkill = 68;
        b.MeleeDefense = 15;
        b.RangedDefense = 10;
        b.Initiative = 125;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 15;
        b.Vision = 8;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_military");

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        local adorn = this.hasSprite("rf_surcoat_adornment") ? this.getSprite("rf_surcoat_adornment") : this.addSprite("rf_surcoat_adornment");
        if (::doesBrushExist("pale_rider_noble_pegasus_scout_" + vStr))
            adorn.setBrush("pale_rider_noble_pegasus_scout_" + vStr);
        adorn.setHorizontalFlipping(!this.isAlliedWithPlayer());
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fast_adaption"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_skirmisher"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exploit_opening"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_tempo"));
    }

    function grantSpearTier( _tierA )
    {
        if (!this.m.Skills.hasSkill("perk.rf_through_the_gaps"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_through_the_gaps"));
        if (_tierA)
        {
            if (!this.m.Skills.hasSkill("perk.mastery.spear"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_spear"));
            if (!this.m.Skills.hasSkill("perk.rf_king_of_all_weapons"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_king_of_all_weapons"));
        }
    }

    function assignRandomEquipment()
    {
        local banner = (!::Tactical.isActive() || ::Tactical.State.isScenarioMode()) ? 3 : ::World.FactionManager.getFaction(this.getFaction()).getBanner();
        this.m.Surcoat = banner;
        this.getSprite("surcoat").setBrush("surcoat_" + (banner < 10 ? "0" + banner : banner));

        // Strict light armor weight 19..22 <= 30
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local bodyScript = ::Math.rand(1, 100) <= 60
                ? "scripts/items/armor/noble_mail_armor"
                : "scripts/items/armor/mail_shirt";
            this.m.Items.equip(::new(bodyScript));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            local headScript = ::MSU.Class.WeightedContainer([
                [1, "scripts/items/helmets/sallet_helmet"],
                [1, "scripts/items/helmets/greatsword_faction_helm"],
                [1, "scripts/items/helmets/rf_sallet_helmet"]
            ]).roll();
            local helm = ::new(headScript);
            if (headScript == "scripts/items/helmets/greatsword_faction_helm" && ("setPlainVariant" in helm))
                try { helm.setVariant(banner); } catch (_e) {}
            this.m.Items.equip(helm);
        }

        local roll = this.getLoadoutRoll();
        if (roll <= 30)
        {
            this.m.HasLanceLoadout = true;
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local lanceScript = this.m.IsMiniboss ? "scripts/items/weapons/pale_heavy_lance" : "scripts/items/weapons/pale_war_lance";
                local lance = ::new(lanceScript);
                this.m.Items.equip(lance);
                lance.setCondition(lance.getConditionMax());
            }
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
            {
                local sh = ::new("scripts/items/shields/faction_heater_shield");
                sh.setFaction(banner);
                this.m.Items.equip(sh);
            }
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                this.m.Items.addToBag(::new("scripts/items/weapons/arming_sword"));

            this.grantSpearTier(this.m.IsMiniboss);
        }
        else if (roll <= 65)
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
                this.m.Items.equip(::new("scripts/items/weapons/light_crossbow"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Ammo))
                this.m.Items.equip(::new("scripts/items/ammo/quiver_of_bolts"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                this.m.Items.addToBag(::new("scripts/items/weapons/arming_sword"));
            if (!this.m.Skills.hasSkill("perk.mastery.crossbow"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_crossbow"));
        }
        else
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
                this.m.Items.equip(::new("scripts/items/weapons/arming_sword"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
            {
                local sh = ::new("scripts/items/shields/faction_heater_shield");
                sh.setFaction(banner);
                this.m.Items.equip(sh);
            }
            ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this, 3);
        }
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("pegasus" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_combat",
            "scripts/skills/perks/perk_pale_wheel_about",
            "scripts/skills/perks/perk_pale_mounted_archery"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }
        if (this.m.IsMiniboss && !this.m.Skills.hasSkill("perk.pale_iron_hooves"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_pale_iron_hooves"));

        local rec = M.newRecord("pegasus", { Source = "enemy", FactoryGiven = true, Champ=M.Enemies.bloodlineFor(this,"noble_pegasus_scout"), TraitChampion=M.Enemies.isActorChampion(this), Variant = this.m.PaleRiderVariant });
        if ("linen_caparison" in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord("linen_caparison", { Source = "enemy" }));
        }
        local st = M.attach(this, rec, { Unit = "noble_pegasus_scout", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local lRoll = this.getLoadoutRoll();
        local r = ::Math.rand(1, 100);
        if (lRoll <= 30)
        {
            this.m.HasLanceLoadout = true;
            if (r <= 35)
            {
                local nl = ::new("scripts/items/weapons/named/named_pale_heavy_lance");
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, nl);
                nl.setCondition(nl.getConditionMax());
            }
            else if (r <= 60)
            {
                local sh = ::new("scripts/items/" + ::Const.Items.NamedShields[::Math.rand(0, ::Const.Items.NamedShields.len() - 1)]);
                this.equipSlotReplacing(::Const.ItemSlot.Offhand, sh);
            }
            else if (r <= 80)
            {
                this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollLightNamedArmor());
            }
            else
            {
                this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollLightNamedHelmet());
            }

            local main = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
            if (main != null && main.getID() == "weapon.pale_war_lance")
            {
                local hl = ::new("scripts/items/weapons/pale_heavy_lance");
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, hl);
                hl.setCondition(hl.getConditionMax());
            }
            this.grantSpearTier(true);
        }
        else if (lRoll <= 65)
        {
            // Crossbow build: strictly no shield
            if (r <= 45)
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, ::new("scripts/items/weapons/named/named_crossbow"));
            else if (r <= 75)
                this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollLightNamedArmor());
            else
                this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollLightNamedHelmet());
        }
        else
        {
            if (r <= 35)
                this.equipSlotReplacing(::Const.ItemSlot.Mainhand, ::new("scripts/items/weapons/named/named_sword"));
            else if (r <= 60)
            {
                local sh = ::new("scripts/items/" + ::Const.Items.NamedShields[::Math.rand(0, ::Const.Items.NamedShields.len() - 1)]);
                this.equipSlotReplacing(::Const.ItemSlot.Offhand, sh);
            }
            else if (r <= 80)
                this.equipSlotReplacing(::Const.ItemSlot.Body, this.rollLightNamedArmor());
            else
                this.equipSlotReplacing(::Const.ItemSlot.Head, this.rollLightNamedHelmet());
        }

        if (!this.m.Skills.hasSkill("perk.relentless"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_relentless"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.human.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
