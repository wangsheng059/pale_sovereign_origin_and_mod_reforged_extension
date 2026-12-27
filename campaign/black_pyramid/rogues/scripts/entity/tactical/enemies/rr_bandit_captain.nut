// =============================================================================
//  Brigand Captain — commander who rallies allies and fights on the front.
//  High bravery/resolve, Rally the Troops (active AI skill),
//  decent 1H+shield. Not a pure support: hits hard and holds the line.
// =============================================================================
this.rr_bandit_captain <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditCaptain;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditCaptain.XP;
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
		b.setValues(::Const.Tactical.Actor.RR_BanditCaptain);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(100, 180);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;
		this.getSprite("shield_icon").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rally_the_troops");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fortified_mind");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");   // элита-лидер

		// --- Optional mod perks -----------------------------------------------
		// Commander archetype leans on Resolve — Doctrine of Endurance converts
		// that Resolve (120 base) into damage reduction + stun immunity.
		// Makes the Captain a genuine morale-linchpin — lose him and the stack crumbles.
		if (::ReforgedRogues.HasAugmenteds)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_doctrine_endurance");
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
				[3, "scripts/items/weapons/arming_sword"],
				[2, "scripts/items/weapons/military_pick"],
				[2, "scripts/items/weapons/warhammer"],
				[2, "scripts/items/weapons/fighting_axe"],
				[1, "scripts/items/weapons/winged_mace"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			local shield = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/shields/heater_shield"],
				[2, "scripts/items/shields/kite_shield"],
			]);
			this.m.Items.equip(::new(shield.roll()));
		}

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
			local offhandItem = this.getOffhandItem();
			if (offhandItem != null && offhandItem.isItemType(::Const.Items.ItemType.Shield))
			{
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_shield_expert");
			}
		}
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_captain");
		return true;
	}
});
