// =============================================================================
//  Brigand Deserter — former soldier in heavy armor with shield and 1H.
//  Defensive front-liner. Shield Expert + Nine Lives + Battle Forged.
// =============================================================================
this.rr_bandit_deserter <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditDeserter;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditDeserter.XP;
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
		b.setValues(::Const.Tactical.Actor.RR_BanditDeserter);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(100, 200);  // Less dirty — armor is maintained
		this.getSprite("shield_icon").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_forged");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fortified_mind");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");

		// --- Optional mod perks -----------------------------------------------
		// Ex-soldier-turned-bandit: high Resolve → damage reduction + stun immunity.
		// Thematically fits the "iron-willed old soldier" archetype.
		if (::ReforgedRogues.HasAugmenteds)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_doctrine_endurance");

		// Survivor lore: he's walked through fire before. 20% fire resist.
		// Only meaningful if the player has fire-damage sources (BP, spells, etc.).
		if (::ReforgedRogues.HasElemental)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_elem_fire_affinity");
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
				[2, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/fighting_axe"],
				[2, "scripts/items/weapons/military_pick"],
				[2, "scripts/items/weapons/morning_star"],
				[2, "scripts/items/weapons/winged_mace"],
				[1, "scripts/items/weapons/flail"],
				[1, "scripts/items/weapons/warhammer"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			local shield = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/shields/kite_shield"],
				[2, "scripts/items/shields/heater_shield"],
			]);
			this.m.Items.equip(::new(shield.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			// Heavy "leader-grade" body armor — this is what makes them distinct
			local armor = ::Reforged.ItemTable.BanditArmorLeader.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 140 || conditionMax > 300) return 0.0;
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
					if (conditionMax < 110 || conditionMax > 300) return 0.0;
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
			local offhandItem = this.getOffhandItem();
			if (offhandItem != null && offhandItem.isItemType(::Const.Items.ItemType.Shield))
			{
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_shield_expert");
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_devastating_strikes");
			}
		}
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}
});
