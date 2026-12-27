// =============================================================================
//  Brigand Veteran — front-line brawler with a two-handed weapon.
//  Inspired by ex-mercenaries who went rogue. Hits hard, soaks hits via Brawny.
// =============================================================================
this.rr_bandit_veteran <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditVeteran;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditVeteran.XP;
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
		b.setValues(::Const.Tactical.Actor.RR_BanditVeteran);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(150, 255);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;
		this.getSprite("helmet_damage").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_bully");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_brawny");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");

		// --- Optional mod perks -----------------------------------------------
		// A grizzled veteran keeps his Melee Skill sharp while his stamina lasts
		// (Ahead of the Curve reads current Initiative and converts to +MS/RS).
		if (::ReforgedRogues.HasAugmenteds)
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_ahead_of_the_curve");
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Two-handed preferred; heavy 1H with no offhand as fallback
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local weapons = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/weapons/greatsword"],
				[2, "scripts/items/weapons/two_handed_mace"],
				[2, "scripts/items/weapons/two_handed_hammer"],
				[2, "scripts/items/weapons/greataxe"],
				[2, "scripts/items/weapons/two_handed_flail"],
				[1, "scripts/items/weapons/longaxe"],
				[1, "scripts/items/weapons/polehammer"],
				[1, "scripts/items/weapons/warbrand"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		// Sometimes a throwing backup
		if (::Math.rand(1, 100) <= 25 && this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			this.m.Items.addToBag(::new("scripts/items/weapons/throwing_spear"));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorLeader.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 120 || conditionMax > 200) return 0.0;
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
					if (conditionMax < 90 || conditionMax > 200) return 0.0;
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
			if (mainhandItem.isItemType(::Const.Items.ItemType.TwoHanded) && ::Reforged.Items.isDuelistValid(mainhandItem))
			{
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");
			}
			else
			{
				::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_formidable_approach");
			}
		}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_veteran");
		return true;
	}
});
