// =============================================================================
//  Nomad Dervish — whirling twin-scimitar fighter. Fastest dual-weapon
//  unit across all factions: Initiative 155 base, Quick pushes ~170.
//  Two-Weapon Fighter gives a 20% free offhand strike after any mainhand
//  swing. He acts before most of your line and may double-strike immediately.
// =============================================================================
this.rr_nomad_dervish <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_NomadDervish;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_NomadDervish.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.SouthernMale;
		this.m.Hairs = ::Const.Hair.SouthernMale;
		this.m.HairColors = ::Const.HairColors.Southern;
		this.m.Beards = ::Const.Beards.Southern;
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rf_bandit_fast_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_NomadDervish);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;

		this.getSprite("socket").setBrush("bust_base_nomads");
		if (::Math.rand(1, 100) <= 40)
			this.getSprite("eye_rings").Visible = true;
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(100, 200);
		this.getSprite("armor").Saturation = 0.9;
		this.getSprite("helmet").Saturation = 0.9;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_florentine_stance");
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
			local weapons = ::MSU.Class.WeightedContainer([
				[4, "scripts/items/weapons/scimitar"],
				[2, "scripts/items/weapons/falchion"],
				[1, "scripts/items/weapons/oriental/saif"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
		{
			local offhand = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/weapons/scimitar"],
				[2, "scripts/items/weapons/oriental/saif"],
				[1, "scripts/items/weapons/falchion"],
			]);
			this.m.Items.equip(::new(offhand.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armors = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/armor/oriental/leather_nomad_robe"],
				[2, "scripts/items/armor/oriental/stitched_nomad_armor"],
				[1, "scripts/items/armor/gambeson"],
			]);
			this.m.Items.equip(::new(armors.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmets = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/helmets/oriental/nomad_light_helmet"],
				[2, "scripts/items/helmets/oriental/nomad_leather_cap"],
				[1, "scripts/items/helmets/oriental/nomad_reinforced_helmet"],
			]);
			this.m.Items.equip(::new(helmets.roll()));
		}
	}

	function onSpawned()
	{
		::Reforged.Skills.addPerkGroupOfEquippedWeapon(this);
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_nomad_dervish");
		return true;
	}
});
