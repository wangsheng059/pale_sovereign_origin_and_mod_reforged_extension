// =============================================================================
//  Brigand Duelist — pit-fighter who never dropped either blade.
//  Twin 1H weapons, arena poise. Two-Weapon Fighter gives him a 20% chance
//  to follow any attack immediately with a free offhand strike.
//  Footwork keeps him mobile; Killing Frenzy rewards the kill.
// =============================================================================
this.rr_bandit_duelist <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditDuelist;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditDuelist.XP;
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
		b.setValues(::Const.Tactical.Actor.RR_BanditDuelist);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(130, 220);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;
		this.getSprite("helmet_damage").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");

		// --- Optional mod perks -----------------------------------------------
		// Two-Weapon Fighter: 20% chance of a free offhand strike after any
		// mainhand attack. Triggers only when an actual weapon sits in Offhand
		// (not a shield or net). The perk self-enables on equip — no UI needed.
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
		// Main hand — sturdy 1H weapons favoured by arena veterans
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local weapons = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/falchion"],
				[1, "scripts/items/weapons/noble_sword"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		// Off hand — always a weapon, never a shield. This is what activates
		// Two-Weapon Fighter. Lighter and shorter than the main blade.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			local offhand = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/falchion"],
				[1, "scripts/items/weapons/noble_sword"],
			]);
			this.m.Items.equip(::new(offhand.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorLeader.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 120 || conditionMax > 180) return 0.0;
					return _weight;
				}
			});
			if (armor == null) armor = "scripts/items/armor/mail_hauberk";
			this.m.Items.equip(::new(armor));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmet = ::Reforged.ItemTable.BanditHelmetLeader.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 90 || conditionMax > 170) return 0.0;
					return _weight;
				}
			});
			if (helmet == null) helmet = "scripts/items/helmets/nasal_helmet_with_mail";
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
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_duelist");
		return true;
	}
});
