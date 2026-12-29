this.rr_skeleton_chief <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonChief;
		this.m.Name = "骷髅首领";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_chief";
	}

	function onInit()
	{
		this.rr_charred_skeleton.onInit();
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 135 : 200;
		b.MeleeSkill = 95;
		b.RangedSkill = 20;
		b.MeleeDefense = 45;
		b.RangedDefense = 15;
		b.ActionPoints = 9;
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");
	}

	function assignRandomEquipment()
	{
		this.m.Items.equip(::new("scripts/items/weapons/rf_guts_sword"));
		// Шлем принудительно варианта 01 (inventory_rf_half_closed_sallet_01).
		local helm = ::new("scripts/items/helmets/rf_half_closed_sallet");
		helm.m.Variant = 1; helm.updateVariant();
		this.m.Items.equip(helm);
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_skeleton_chief");
		return true;
	}
});
