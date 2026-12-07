// T3+ Crusader Witch Hunter (圣教猎巫人): HP 68 glass-cannon skirmisher, 50% Heavy Crossbow / 50% Mercenary-style Melee.
this.pale_crusader_witch_hunter <- ::inherit("scripts/entity/tactical/human", {
    m = {
        ForceCrossbowMode = null // null = 50/50 random, true = Form A Crossbow, false = Form B Mercenary Melee
    },
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderWitchHunter;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderWitchHunter.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.CommonMale;
        this.m.HairColors = ::Const.HairColors.All;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_ranged_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderWitchHunter);
        b.Vision = 8;
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints; // Strictly 68 HP
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_footwork"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
    }

    function assignRandomEquipment()
    {
        local isCrossbow = this.m.ForceCrossbowMode != null ? this.m.ForceCrossbowMode : (::Math.rand(1, 100) <= 50);

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_witch_coat"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_witch_hat"));

        if (isCrossbow)
        {
            // Form A (50%): Precision Heavy Crossbowman + Noble military_ranged_agent
            this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_ranged_agent");
            this.m.AIAgent.setActor(this);
            this.m.AIAgent.onAddBehaviors();

            local xbow = ::new("scripts/items/weapons/pale_crusader_crossbow");
            this.m.Items.equip(xbow);
            this.m.Items.equip(::new("scripts/items/ammo/quiver_of_bolts"));

            local sidearms = ["weapons/arming_sword", "weapons/morning_star", "weapons/rondel_dagger"];
            this.m.Items.addToBag(::new("scripts/items/" + sidearms[::Math.rand(0, sidearms.len() - 1)]));
            if (::Math.rand(1, 100) <= 25)
            {
                this.m.Items.addToBag(::new(::Math.rand(0, 1) == 0 ? "scripts/items/tools/throwing_net" : "scripts/items/tools/holy_water_item"));
            }

            this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_crossbow"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_steady_brace"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_iron_sights"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_marksmanship"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_through_the_ranks"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_bullseye"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_entrenched"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_nailed_it"));
            ::Reforged.Skills.addPerkGroupOfWeapon(this, xbow, 7);
        }
        else
        {
            // Form B (50%): Mercenary-style Melee Witch Hunter + Noble military_melee_agent
            this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_melee_agent");
            this.m.AIAgent.setActor(this);
            this.m.AIAgent.onAddBehaviors();

            local isOneHanded = ::Math.rand(1, 100) <= 60;
            local w = null;
            if (isOneHanded)
            {
                local oneHPool = [
                    "weapons/hand_axe",
                    "weapons/fighting_spear",
                    "weapons/morning_star",
                    "weapons/falchion",
                    "weapons/arming_sword",
                    "weapons/flail",
                    "weapons/military_pick",
                    "weapons/three_headed_flail",
                    "weapons/scimitar",
                    "weapons/pale_crusader_sword",
                    "weapons/pale_crusader_mace",
                    "weapons/pale_crusader_warhammer"
                ];
                w = ::new("scripts/items/" + oneHPool[::Math.rand(0, oneHPool.len() - 1)]);
                this.m.Items.equip(w);

                if (::Math.rand(1, 100) <= 75)
                {
                    local shPool = [
                        "shields/wooden_shield",
                        "shields/heater_shield",
                        "shields/kite_shield",
                        "shields/pale_crusader_kite_shield"
                    ];
                    this.m.Items.equip(::new("scripts/items/" + shPool[::Math.rand(0, shPool.len() - 1)]));
                    this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
                }
                else
                {
                    this.m.Items.equip(::new("scripts/items/tools/throwing_net"));
                    this.m.Skills.add(::new("scripts/skills/perks/perk_duelist"));
                }

                if (::Math.rand(1, 100) <= 60)
                {
                    if (::Math.rand(1, 100) <= 75)
                    {
                        local throwPool = ["weapons/throwing_axe", "weapons/javelin", "weapons/throwing_spear"];
                        this.m.Items.addToBag(::new("scripts/items/" + throwPool[::Math.rand(0, throwPool.len() - 1)]));
                        this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_throwing"));
                    }
                    else
                    {
                        this.m.Items.addToBag(::new("scripts/items/tools/holy_water_item"));
                    }
                }
            }
            else
            {
                local twoHPool = [
                    "weapons/billhook",
                    "weapons/pike",
                    "weapons/warbrand",
                    "weapons/longsword",
                    "weapons/polehammer",
                    "weapons/bardiche",
                    "weapons/rf_kriegsmesser",
                    "weapons/rf_greatsword"
                ];
                w = ::new("scripts/items/" + twoHPool[::Math.rand(0, twoHPool.len() - 1)]);
                this.m.Items.equip(w);
                this.m.Skills.add(::new("scripts/skills/perks/perk_reach_advantage"));
            }

            this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_skirmisher"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_double_strike"));
            if (w != null)
                ::Reforged.Skills.addPerkGroupOfWeapon(this, w, 7);
        }
    }
});
