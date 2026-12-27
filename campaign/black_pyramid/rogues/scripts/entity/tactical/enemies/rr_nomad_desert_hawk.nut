// =============================================================================
//  Nomad Desert Hawk — the only enemy in the game who fires a bow while
//  standing in melee range. Close Combat Archer removes the "can't use
//  ranged while engaged" penalty for bows. Quick bumps Init by +10% so
//  he fires the first shot of the battle before your front line responds.
//  After the quiver empties he draws his scimitar from the bag.
// =============================================================================
this.rr_nomad_desert_hawk <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_NomadDesertHawk;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_NomadDesertHawk.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.SouthernMale;
		this.m.Hairs = ::Const.Hair.SouthernMale;
		this.m.HairColors = ::Const.HairColors.Southern;
		this.m.Beards = ::Const.Beards.Southern;
		// hd_nomad_ranged_agent есть только в Hardened; без него берём его же базу
		// (bandit_ranged_agent — базовый/Reforged), чтобы ястреб стрелял в любой связке.
		// Close Combat Archer: keeps shooting in melee range instead of drawing the
		// scimitar while he still has arrows (loose nomad formation inside).
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_close_archer_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_NomadDesertHawk);
		b.ActionPoints += 1;   // +1 AP: успевает и сместиться, и выстрелить
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;

		this.getSprite("socket").setBrush("bust_base_nomads");
		if (::Math.rand(1, 100) <= 35)
			this.getSprite("eye_rings").Visible = true;
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(100, 200);
		this.getSprite("armor").Saturation = 0.9;
		this.getSprite("helmet").Saturation = 0.9;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_pathfinder");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bullseye");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_flaming_arrows");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_close_combat_archer");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_quick");
		}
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
			local bow = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/oriental/composite_bow"],
				[1, "scripts/items/weapons/short_bow"],
			]);
			this.m.Items.equip(::new(bow.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Ammo))
		{
			this.m.Items.equip(::new("scripts/items/ammo/quiver_of_arrows"));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			local melee = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/scimitar"],
				[2, "scripts/items/weapons/oriental/qatal_dagger"],
				[1, "scripts/items/weapons/falchion"],
			]);
			this.m.Items.addToBag(::new(melee.roll()));
		}

		// Запасной колчан в сумке (второй): при опустевшем основном
		// стрелок с Quick Hands свободно переоденет его.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			this.m.Items.addToBag(::new("scripts/items/ammo/quiver_of_arrows"));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armors = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/armor/oriental/leather_nomad_robe"],
				[2, "scripts/items/armor/oriental/stitched_nomad_armor"],
				[1, "scripts/items/armor/oriental/nomad_robe"],
			]);
			this.m.Items.equip(::new(armors.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			// Топовый арабский head wrap без штрафа к обзору (Vision 0) —
			// стрелку критичен полный радиус зрения.
			this.m.Items.equip(::new("scripts/items/helmets/oriental/desert_stalker_head_wrap"));
		}
	}

	function onSpawned()
	{
		::Reforged.Skills.addPerkGroupOfEquippedWeapon(this, 4);
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_nomad_desert_hawk");
		return true;
	}
});
