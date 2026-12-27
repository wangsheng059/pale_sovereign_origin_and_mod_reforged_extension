// =============================================================================
//  Brigand Blademaster — the rarest and most dangerous of the twin-weapon
//  fighters. He carries both perks of the system: Two-Weapon Fighter (20%
//  free offhand attack) AND Florentine Stance (+Melee Defense from Resolve,
//  raises offhand follow-up chance from 20% to 25%). High Resolve (95) means
//  the stance bonus is meaningful. Heavy 1H weapons in both hands — no daggers,
//  no finesse; this is earned brutality. HardMax = 1 per party.
// =============================================================================
this.rr_bandit_blademaster <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditBlademaster;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditBlademaster.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rf_bandit_leader_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BanditBlademaster);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(100, 190);  // Battle-worn but not a slob
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;
		this.getSprite("helmet_damage").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_brawny");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fortified_mind");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");   // элитный дуэлянт

		// --- Optional mod perks -----------------------------------------------
		// Full twin-weapon suite — both perks active simultaneously:
		//   Two-Weapon Fighter: 20% free offhand strike on any mainhand hit.
		//   Florentine Stance:  +Melee Defense from Resolve (cap +15), raises
		//     follow-up chance from 20% to 25%.
		// With Resolve 95 the stance bonus is roughly +9 Melee Defense on top
		// of his already respectable 30. Treat him like a mini-boss.
		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_florentine_stance");
		}
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Main hand — heavy 1H. The Blademaster doesn't dance; he dominates.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local weapons = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/military_pick"],
				[2, "scripts/items/weapons/warhammer"],
				[2, "scripts/items/weapons/fighting_axe"],
				[1, "scripts/items/weapons/winged_mace"],
				[1, "scripts/items/weapons/morning_star"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		// Off hand — a proper weapon, not a dagger. Both hands hit hard.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			local offhand = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/fighting_axe"],
				[2, "scripts/items/weapons/falchion"],
				[1, "scripts/items/weapons/hand_axe"],
				[1, "scripts/items/weapons/military_pick"],
			]);
			this.m.Items.equip(::new(offhand.roll()));
		}

		// Medium-heavy armour — earned over a long career
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorLeader.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 130 || conditionMax > 300) return 0.0;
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
					if (conditionMax < 100 || conditionMax > 300) return 0.0;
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
			// If the stance perk wasn't added (no Augmenteds), give him Duelist
			// so the second weapon isn't completely wasted on skill access.
			if (!::ReforgedRogues.HasAugmenteds)
			{
				local offhandItem = this.getOffhandItem();
				if (offhandItem != null && offhandItem.isItemType(::Const.Items.ItemType.OneHanded))
					::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");
			}
		}
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_blademaster");
		return true;
	}
});
