// =============================================================================
//  Brigand Ironbreaker — a former tribesman who learned one thing: iron breaks.
//
//  Role: hard counter to heavily armored targets. Every hit deals bonus HP
//  damage proportional to the target's current armor condition (Woe of Iron).
//  Not fast, not subtle — relentless and lethal against plate.
//
//  Weapons:
//    40% — two_handed_spiked_mace  (2H; Cudgel + Strike Down)
//    60% — dual axehammer          (1H; Hammer + Split Shield in each hand)
//
//  Perks (static):
//    Berserk         — kills restore AP and reduce fatigue; chains fights
//    Colossus        — bonus HP pool; he tanks hits to stay in range
//    Killing Frenzy  — free attack after a kill; punishes grouped armor
//    Brawny          — +5 raw min/max damage; every swing carries iron-weight
//
//  Conditional (HasAugmenteds):
//    Woe of Iron     — bonus HP damage on every melee hit scaling with target armor
//    Two-Weapon Fighter — for dual-axehammer variant: 20% follow-up on basic attacks
//    Duelist         — for 2H variant when weapon qualifies (Reforged standard)
//
//  Armor: heavy barbarian iron — he wears what he took from enemies he broke.
// =============================================================================

this.rr_bandit_berserker <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type      = ::Const.EntityType.RR_BanditBerserker;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP        = ::Const.Tactical.Actor.RR_BanditBerserker.XP;
		this.human.create();
		this.m.Faces      = ::Const.Faces.AllMale;
		this.m.Hairs      = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards     = ::Const.Beards.Raider;
		this.m.AIAgent    = ::new("scripts/ai/tactical/agents/rf_bandit_tough_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BanditBerserker);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints    = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();

		// Barbarian bust — he's a tribesman who crossed over to banditry
		this.getSprite("socket").setBrush("bust_base_wildmen_01");

		// Tattoos (same pattern as Hardened barbarian champions)
		local tattoos = [3, 4, 5, 6];
		if (::Math.rand(1, 100) <= 66)
		{
			local tattoo_body = this.getSprite("tattoo_body");
			local body        = this.getSprite("body");
			tattoo_body.setBrush("tattoo_0" + ::MSU.Array.rand(tattoos) + "_" + body.getBrush().Name);
			tattoo_body.Visible = true;
		}
		if (::Math.rand(1, 100) <= 50)
		{
			local tattoo_head = this.getSprite("tattoo_head");
			tattoo_head.setBrush("tattoo_0" + ::MSU.Array.rand(tattoos) + "_head");
			tattoo_head.Visible = true;
		}

		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha   = ::Math.rand(200, 255);  // Covered in grime and old blood

		// ── Static perks ──────────────────────────────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_berserk");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_colossus");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_brawny");

		// ── Optional mod perks ────────────────────────────────────────────────
		// Woe of Iron: +8% of target's current armor HP as bonus direct HP
		// damage on every melee hit (cap +20). This IS the Ironbreaker's core
		// identity — the harder the armor, the more it hurts the wearer.
		// Броня-скиллы: тяжёлый айронбрейкер носит толстый металл.
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_forged");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");

		if (::ReforgedRogues.HasAugmenteds)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hr_woe_of_iron");
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// 40% chance: brutal 2H mace — one weapon, maximum impact per swing.
		// 60% chance: dual axehammers — twice the chances to crush through plate.
		local useDualOneHanded = (::Math.rand(1, 100) <= 60);

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			if (useDualOneHanded)
			{
				// 1H mainhand axehammer — pairs with offhand below
				this.m.Items.equip(::new("scripts/items/weapons/winged_mace"));
			}
			else
			{
				// 2H mace — both variants are heavy barbarian bludgeons
				local twohandedWeapons = ::MSU.Class.WeightedContainer([
					[3, "scripts/items/weapons/barbarians/two_handed_spiked_mace"],
					[2, "scripts/items/weapons/barbarians/skull_hammer"],
				]);
				this.m.Items.equip(::new(twohandedWeapons.roll()));
			}
		}

		// Off hand — second axehammer for the dual-wield variant
		if (useDualOneHanded && this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			this.m.Items.equip(::new("scripts/items/weapons/winged_mace"));
		}

		// Body armor: heavy barbarian iron — looted from those who wore it wrong
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armors = ::MSU.Class.WeightedContainer([
				[5, "scripts/items/armor/barbarians/heavy_iron_armor"],
				[2, "scripts/items/armor/barbarians/reinforced_animal_hide_armor"],
				[1, "scripts/items/armor/leather_scale_armor"],
			]);
			this.m.Items.equip(::new(armors.roll()));
		}

		// Helmet: crude but solid
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmets = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/helmets/barbarians/closed_scrap_metal_helmet"],
				[3, "scripts/items/helmets/barbarians/crude_faceguard_helmet"],
				[1, "scripts/items/helmets/barbarians/heavy_horned_plate_helmet"],
			]);
			this.m.Items.equip(::new(helmets.roll()));
		}
	}

	function onSpawned()
	{
		local mainhandItem = this.getMainhandItem();
		if (mainhandItem == null) return;

		// Все три перка ветки Reforged того оружия, с которым он появился
		// (у каждой оружейной ветки их ровно три: напр. булава — Concussive Strikes, Mace Mastery, Bone Breaker).
		::Reforged.Skills.addPerkGroupOfEquippedWeapon(this);
		// Дуэлянт — всегда (сам перк работает, только если оружие ему подходит).
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");

		if (::ReforgedRogues.HasAugmenteds)
		{
			local offhandItem = this.getOffhandItem();
			if (offhandItem != null && offhandItem.isItemType(::Const.Items.ItemType.OneHanded))
			{
				// Dual 1H with Augmenteds: Two-Weapon Fighter grants 20% follow-up on basic attacks.
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_florentine_stance");
			}
		}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_berserker");
		return true;
	}
});
