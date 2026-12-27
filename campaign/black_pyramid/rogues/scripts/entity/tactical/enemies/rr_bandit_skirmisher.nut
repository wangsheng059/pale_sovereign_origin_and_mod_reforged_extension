// =============================================================================
//  Brigand Skirmisher — opens with thrown weapons, then closes to melee.
//  Medium initiative, Throwing Mastery + Quick Hands to swap to a 1H blade
//  after the volley. Poke and Kite (Augmenteds) converts his Init into flat
//  bonus damage on the throw — Initiative 120 gives roughly +12 damage on top.
//  A nuisance at range, a genuine threat in melee once he's closed the gap.
// =============================================================================
this.rr_bandit_skirmisher <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditSkirmisher;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditSkirmisher.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		// Skirmisher is a hybrid — melee agent is fine, he'll throw when he can
		// rf_bandit_fast_agent + net throwing
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_skirmisher_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BanditSkirmisher);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(140, 230);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_mastery_throwing");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");

		// --- Optional mod perks -----------------------------------------------
		// Poke and Kite: 8% of current Initiative added as flat damage to every
		// attack that costs AP (i.e. every throw and every melee swing), capped
		// at +15. His Init of 120 means roughly +9-10 bonus damage per hit.
		// More meaningful on the throwing volley where each weapon hits once.
		if (::ReforgedRogues.HasAugmenteds)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_poke_and_kite");
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Main hand — a throwing weapon first; after the throw he draws the bag
		// weapon via Quick Hands.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local thrown = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/javelin"],
				[3, "scripts/items/weapons/throwing_spear"],
				[2, "scripts/items/weapons/throwing_axe"],
			]);
			this.m.Items.equip(::new(thrown.roll()));
		}

		// Bag — the melee fallback he swaps to after throwing
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			local melee = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/fighting_axe"],
				[2, "scripts/items/weapons/hand_axe"],
				[1, "scripts/items/weapons/military_cleaver"],
				[1, "scripts/items/weapons/scramasax"],
			]);
			this.m.Items.addToBag(::new(melee.roll()));
		}

		// Sometimes a throwing net in the offhand (thrown via ai_attack_throw_net)
		if (::Math.rand(1, 100) <= 25 && this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			this.m.Items.equip(::new("scripts/items/tools/throwing_net"));
		}

		// Sometimes a second throwing weapon in the bag for a second volley
		// (throwing weapons are main-hand items: the offhand would not take them)
		if (::Math.rand(1, 100) <= 50 && this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			local extra = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/weapons/javelin"],
				[2, "scripts/items/weapons/throwing_axe"],
				[1, "scripts/items/weapons/throwing_spear"],
			]);
			this.m.Items.addToBag(::new(extra.roll()));
		}

		// Medium armour — mobile but not fragile
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorFast.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 50 || conditionMax > 145) return 0.0;
					return _weight;
				}
			});
			if (armor == null) armor = "scripts/items/armor/leather_lamellar";
			this.m.Items.equip(::new(armor));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmet = ::Reforged.ItemTable.BanditHelmetFast.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 35 || conditionMax > 100) return 0.0;
					return _weight;
				}
			});
			if (helmet == null) helmet = "scripts/items/helmets/mail_coif";
			this.m.Items.equip(::new(helmet));
		}
	}

	function onSpawned()
	{
		local mainhandItem = this.getMainhandItem();
		if (mainhandItem != null)
		{
			::Reforged.Skills.addPerkGroupOfEquippedWeapon(this);
		}
	}
});
