// =============================================================================
//  Nomad Sand Stalker — desert ambusher. Shadow Reaper gives +10% to
//  MS/RS/Init/Resolve at night and underground. His Init 162 → ~178 in
//  the dark. Poke and Kite adds ~13 flat bonus damage per hit on top.
//  Always has kohl/dark eyes — fights better in darkness than in daylight.
// =============================================================================
this.rr_nomad_sand_stalker <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_NomadSandStalker;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_NomadSandStalker.XP;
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
		b.setValues(::Const.Tactical.Actor.RR_NomadSandStalker);
		b.ActionPoints += 1;   // +1 AP: успевает зайти в тыл и ударить
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;

		this.getSprite("socket").setBrush("bust_base_nomads");
		this.getSprite("eye_rings").Visible = true;  // Always — concealment
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(150, 240);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_backstabber");
	        ::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_flow");
		// Активный Adrenaline (нажимной): скилл помечен AIBehaviorID.Adrenaline,
		// а rf_bandit_fast_agent наследует базовое боевое поведение, куда это
		// поведение входит -> AI сам его применяет (как у варваров).
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/actives/adrenaline_skill");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_shadow_reaper");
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
				[3, "scripts/items/weapons/oriental/qatal_dagger"],
				[3, "scripts/items/weapons/rondel_dagger"],
				[2, "scripts/items/weapons/dagger"],
				[1, "scripts/items/weapons/scimitar"],
			]);
			this.m.Items.equip(::new(weapons.roll()));
		}

		if (::Math.rand(1, 100) <= 40 && this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
		{
			local javelin = ::new("scripts/items/weapons/javelin");
			javelin.m.Ammo = 1;
			this.m.Items.addToBag(javelin);
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armors = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/armor/oriental/leather_nomad_robe"],
				[2, "scripts/items/armor/oriental/nomad_robe"],
				[1, "scripts/items/armor/linen_tunic"],
			]);
			this.m.Items.equip(::new(armors.roll()));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmets = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/helmets/oriental/nomad_leather_cap"],
				[2, "scripts/items/helmets/hood"],
				[1, "scripts/items/helmets/oriental/nomad_light_helmet"],
			]);
			this.m.Items.equip(::new(helmets.roll()));
		}
	}

	function onSpawned()
	{
		::Reforged.Skills.addMasteryOfEquippedWeapon(this);
	}
});
