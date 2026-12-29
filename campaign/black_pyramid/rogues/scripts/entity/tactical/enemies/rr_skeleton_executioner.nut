// Skeleton Executioner — чёрный скелет на основе Скелета-Воина, в коническом шлеме.
// Двуручный ржавый варварский топор (heavy_rusty_axe), 12 ОД, HP на ~треть меньше Воина (150 -> 100).
// perk_rotation идёт от базы (rr_skeleton_base) и активно применяется AI (как у Baron),
// а лишние ОД (12) дают простор ротировать + бить.
this.rr_skeleton_executioner <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonExecutioner;
		this.m.Name = "骷髅刽子手";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_executioner";
	}
	function onInit()
	{
		this.rr_charred_skeleton.onInit();   // в т.ч. perk_rotation от базы
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 95 : 100;          // ~на треть меньше Воина (150)
		b.MeleeSkill = 80;          // как у Воина
		b.MeleeDefense = 30;
		b.RangedDefense = 10;
		b.ActionPoints = 12;        // больше ОД — активнее ротация + удар
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
	}
	function assignRandomEquipment()
	{
		// 50% палач-меч / 50% двуручный ржавый варварский топор; чемпиону — именные версии.
		if (this.m.IsMiniboss)
			this.m.Items.equip(::new(::Math.rand(1, 2) == 1 ? "scripts/items/weapons/named/named_exesword" : "scripts/items/weapons/named/named_heavy_rusty_axe"));
		else
			this.m.Items.equip(::new(::Math.rand(1, 2) == 1 ? "scripts/items/weapons/exesword" : "scripts/items/weapons/barbarians/heavy_rusty_axe"));
		// Шлем принудительно варианта 01 (inventory_rf_conical_billed_helmet_01).
		local helm = ::new("scripts/items/helmets/rf_conical_billed_helmet");
		helm.m.Variant = 1; helm.updateVariant();
		this.m.Items.equip(helm);
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_skeleton_executioner");
		return true;
	}
});
