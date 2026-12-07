// T3+ Crusader Oathbringer (圣教执誓者, champion-eligible): enhanced stats + 1 of 7 enemy-safe Crusader Oaths (no custom active spells).
this.pale_crusader_oathbringer <- ::inherit("scripts/entity/tactical/human", {
    m = {
        ForcedOathScript = null
    },
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderOathbringer;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderOathbringer.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.CommonMale;
        this.m.HairColors = ::Const.HairColors.Young;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_melee_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderOathbringer);
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_lone_wolf"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_skirmisher"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vigorous_assault"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_bulwark"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_rebuke"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_fresh_and_furious"));
    }

    function assignCrusaderOath()
    {
        if (this.m.ForcedOathScript != null)
        {
            this.m.Skills.add(::new(this.m.ForcedOathScript));
            return;
        }
        local hasShield = this.getOffhandItem() != null && this.getOffhandItem().isItemType(::Const.Items.ItemType.Shield);
        local mh = this.getMainhandItem();
        local isTwoHandOrDouble = mh != null && (mh.isItemType(::Const.Items.ItemType.TwoHanded) || this.getOffhandItem() == null);

        local pool = [];
        // 30%+ high weight for Righteousness
        pool.push("pale_co_righteousness_trait");
        pool.push("pale_co_righteousness_trait");
        pool.push("pale_co_righteousness_trait");
        pool.push("pale_co_honor_trait");
        pool.push("pale_co_valor_trait");
        pool.push("pale_co_endurance_trait");
        pool.push("pale_co_distinction_trait");
        if (this.m.IsMiniboss || ::PaleSovereign.crusaderStage() >= 1)
        {
            pool.push("pale_co_distinction_trait");
            pool.push("pale_co_righteousness_trait");
        }
        if (hasShield)
        {
            pool.push("pale_co_fortification_trait");
            pool.push("pale_co_fortification_trait");
        }
        if (isTwoHandOrDouble)
        {
            pool.push("pale_co_wrath_trait");
            pool.push("pale_co_wrath_trait");
        }

        local pick = pool[::Math.rand(0, pool.len() - 1)];
        this.m.Skills.add(::new("scripts/skills/traits/crusader_oaths/" + pick));
    }

    function assignRandomEquipment()
    {
        local mh = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mh == null)
        {
            local wPool = [
                "weapons/pale_crusader_sword",
                "weapons/pale_crusader_warhammer",
                "weapons/pale_crusader_mace",
                "weapons/pale_crusader_greatsword",
                "weapons/pale_crusader_great_hammer"
            ];
            mh = ::new("scripts/items/" + wPool[::Math.rand(0, wPool.len() - 1)]);
            this.m.Items.equip(mh);
        }
        if (mh != null)
            ::Reforged.Skills.addPerkGroupOfWeapon(this, mh, 7);

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand) && mh != null && mh.isItemType(::Const.Items.ItemType.OneHanded))
        {
            if (::Math.rand(1, 100) <= 55)
            {
                this.m.Items.equip(::new("scripts/items/shields/pale_crusader_kite_shield"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
            }
            else
            {
                this.m.Skills.add(::new("scripts/skills/perks/perk_duelist"));
            }
        }
        else if (mh != null && mh.isItemType(::Const.Items.ItemType.TwoHanded))
        {
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_man_of_steel"));
        }

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_oath_hauberk"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_oath_helm"));

        this.assignCrusaderOath();
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local namedW = [
            "weapons/named/named_pale_crusader_greatsword",
            "weapons/named/named_pale_crusader_great_hammer",
            "weapons/named/named_pale_crusader_sword",
            "weapons/named/named_pale_crusader_warhammer"
        ];
        local namedA = [
            "armor/named/named_pale_crusader_oath_hauberk",
            "helmets/named/named_pale_crusader_oath_helm"
        ];
        if (::Math.rand(1, 100) <= 65)
            this.m.Items.equip(::new("scripts/items/" + namedW[::Math.rand(0, namedW.len() - 1)]));
        if (::Math.rand(1, 100) <= 65 || this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            this.m.Items.equip(::new("scripts/items/" + namedA[::Math.rand(0, namedA.len() - 1)]));

        this.m.ForcedOathScript = ::Math.rand(0, 1) == 0
            ? "scripts/skills/traits/crusader_oaths/pale_co_distinction_trait"
            : "scripts/skills/traits/crusader_oaths/pale_co_righteousness_trait";
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        return true;
    }
});
