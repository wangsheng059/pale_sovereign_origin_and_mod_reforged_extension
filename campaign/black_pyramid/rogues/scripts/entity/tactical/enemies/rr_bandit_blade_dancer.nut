// =============================================================================
//  Brigand Blade Dancer — street duelist who turned speed into art.
//  The highest Initiative of the twin-weapon trio. Nimble keeps him alive
//  in light armour; Two-Weapon Fighter means his first turn can become two
//  attacks before the player reacts. Goes down fast under sustained pressure —
//  but he almost never lets it get that far.
// =============================================================================
this.rr_bandit_blade_dancer <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditBladeDancer;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditBladeDancer.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rf_bandit_fast_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BanditBladeDancer);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(160, 240);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");

		// --- Optional mod perks -----------------------------------------------
		// Two-Weapon Fighter: the offhand dagger becomes a lethal follow-up.
		// With Init 140 he acts before most of the player's roster — the 20%
		// free strike on top makes him disproportionately dangerous for his HP.
		if (::ReforgedRogues.HasAugmenteds)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_florentine_stance");
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Main hand — fast, light 1H. Swords and cleavers favoured.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local weapons = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/falchion"],
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/scramasax"],
				[1, "scripts/items/weapons/arming_sword"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		// Off hand — always a weapon. Short, quick, deadly on the free proc.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			local offhand = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/falchion"],
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/scramasax"],
				[1, "scripts/items/weapons/arming_sword"],
			]);
			this.m.Items.equip(::new(offhand.roll()));
		}

		// Light armour — Nimble only helps while it stays light
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorFast.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 80 || conditionMax > 175) return 0.0;
					return _weight;
				}
			});
			if (armor != null) this.m.Items.equip(::new(armor));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmet = ::Reforged.ItemTable.BanditHelmetFast.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 60 || conditionMax > 160) return 0.0;
					return _weight;
				}
			});
			if (helmet != null) this.m.Items.equip(::new(helmet));
		}
	}

	function onSpawned()
	{
		local mainhandItem = this.getMainhandItem();
		if (mainhandItem != null)
		{
			::Reforged.Skills.addPerkGroupOfEquippedWeapon(this);
		}
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}
});
