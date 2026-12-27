// =============================================================================
//  Northern Ironbreaker — barbarian anti-armour specialist. Woe of Iron
//  (perk_rr_woe_of_iron) deals direct HP damage equal to 8% of the target's
//  current armour on every melee hit — bypassing remaining armour entirely.
//  The heavier the brother's plate, the harder this barbarian punishes it.
//  High HP and Stamina; slow. He doesn't dodge — he absorbs and repays.
// =============================================================================
this.rr_barbarian_ironbreaker <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BarbarianIronbreaker;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BarbarianIronbreaker.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rf_bandit_tough_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BarbarianIronbreaker);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;

		// Barbarian appearance — heavily tattooed, battle-scarred
		this.getSprite("socket").setBrush("bust_base_wildmen_01");
		local tattooNums = [3, 4, 5, 6];
		if (::Math.rand(1, 100) <= 80)
		{
			local body = this.getSprite("body");
			local tattoo = this.getSprite("tattoo_body");
			tattoo.setBrush("tattoo_0" + ::MSU.Array.rand(tattooNums) + "_" + body.getBrush().Name);
			tattoo.Visible = true;
		}
		if (::Math.rand(1, 100) <= 60)
		{
			local tattoo = this.getSprite("tattoo_head");
			tattoo.setBrush("tattoo_0" + ::MSU.Array.rand(tattooNums) + "_head");
			tattoo.Visible = true;
		}
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;
		this.getSprite("helmet_damage").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_colossus");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_pathfinder");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_vigorous_assault");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_survival_instinct");

		// Woe of Iron: on every melee hit, deal 8% of target's current armour
		// as direct HP damage (bypasses remaining armour, capped at +20).
		// Defined in BP_Augmenteds alongside the other RR perks.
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
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local weapons = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/barbarians/heavy_rusty_axe"],
				[3, "scripts/items/weapons/barbarians/rusty_warblade"],
				[2, "scripts/items/weapons/barbarians/antler_cleaver"],
				[1, "scripts/items/weapons/greataxe"],
				[1, "scripts/items/weapons/two_handed_hammer"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armors = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/armor/barbarians/heavy_iron_armor"],
				[2, "scripts/items/armor/barbarians/reinforced_animal_hide_armor"],
				[1, "scripts/items/armor/barbarians/scrap_metal_armor"],
			]);
			this.m.Items.equip(::new(armors.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmets = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/helmets/barbarians/crude_faceguard_helmet"],
				[2, "scripts/items/helmets/barbarians/bear_headpiece"],
				[1, "scripts/items/helmets/barbarians/heavy_horned_plate_helmet"],
			]);
			this.m.Items.equip(::new(helmets.roll()));
		}
	}

	function onSpawned()
	{
		::Reforged.Skills.addMasteryOfEquippedWeapon(this);
		local weapon = this.getMainhandItem();
		if (weapon != null && weapon.isItemType(::Const.Items.ItemType.TwoHanded))
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_sweeping_strikes");
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_barbarian_ironbreaker");
		return true;
	}
});
