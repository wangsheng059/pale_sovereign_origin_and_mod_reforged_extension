this.rr_skeleton_skullwarrior <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonSkullWarrior;
		this.m.Name = "骷髅战士";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_skullwarrior";
	}

	function onInit()
	{
		this.rr_charred_skeleton.onInit();
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 100 : 140;
		b.MeleeSkill = 85;
		b.RangedSkill = 20;
		b.MeleeDefense = 35;
		b.RangedDefense = 10;
		b.ActionPoints = 9;
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
	}

	function assignRandomEquipment()
	{
		// Swordlance (the southern "scythe" of the Blade Dancer); the champion gets the named one
		this.m.Items.equip(::new(this.m.IsMiniboss ? "scripts/items/weapons/named/named_swordlance" : "scripts/items/weapons/oriental/swordlance"));
		// Шлем — настоящий rf_sallet_helmet с ТЁМНЫМ подбоем.
		// Hardened хукает rf_sallet_helmet и через ::Hardened.util.impersonateHelmet
		// подменяет его внешность на rf_padded_sallet_helmet (светлый стёганый подбой) —
		// на открытом скелете это видно. Возвращаем родной VariantString, чтобы на
		// модели был тёмный подбой. Без Hardened это просто no-op.
		local helm = ::new("scripts/items/helmets/rf_sallet_helmet");
		helm.m.VariantString = "rf_sallet_helmet";
		helm.m.Variant = 1;
		helm.updateVariant();
		this.m.Items.equip(helm);
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_skeleton_skullwarrior");
		return true;
	}
});
