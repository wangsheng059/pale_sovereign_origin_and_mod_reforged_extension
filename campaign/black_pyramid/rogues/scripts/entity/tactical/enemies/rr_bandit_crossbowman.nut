// =============================================================================
//  Brigand Crossbowman — patient sniper with a heavy crossbow.
//  High ranged skill, Bullseye + Crossbow Mastery. Squishy in melee.
// =============================================================================
this.rr_bandit_crossbowman <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditCrossbowman;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditCrossbowman.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		// rr_crossbow_agent = bandit_ranged_agent with a reload that is not
		// scared off by nearby enemies (otherwise he never reloads after the first shot).
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_crossbow_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BanditCrossbowman);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(150, 220);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bullseye");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_mastery_crossbow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_gifted");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_anticipation");

		// --- Optional mod perks -----------------------------------------------
		// Steady-handed sniper: high Init turns into +Ranged Skill (cap +20).
		// His Init is 95 — gives him roughly +9-10 RS at full stamina.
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
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
		{
			local weapons = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/heavy_crossbow"],
				[2, "scripts/items/weapons/crossbow"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Ammo))
		{
			this.m.Items.equip(::new("scripts/items/ammo/quiver_of_bolts"));
		}

		// Melee fallback in the bag — they'll draw it if rushed
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			local backup = ::MSU.Class.WeightedContainer([
				[2, "scripts/items/weapons/scramasax"],
				[2, "scripts/items/weapons/hand_axe"],
				[1, "scripts/items/weapons/military_cleaver"],
			]);
			this.m.Items.addToBag(::new(backup.roll()));
		}

		// Запасной колчан в сумке (второй): при опустевшем основном
		// стрелок с Quick Hands свободно переоденет его.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			this.m.Items.addToBag(::new("scripts/items/ammo/quiver_of_bolts"));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorRanged.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 40 || conditionMax > 95) return 0.0;
					return _weight;
				}
			});
			if (armor == null) armor = "scripts/items/armor/padded_leather";
			this.m.Items.equip(::new(armor));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmet = ::Reforged.ItemTable.BanditHelmetRanged.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 20 || conditionMax > 60) return 0.0;
					return _weight;
				}
			});
			if (helmet == null) helmet = "scripts/items/helmets/open_leather_cap";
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

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_crossbowman");
		return true;
	}
});
