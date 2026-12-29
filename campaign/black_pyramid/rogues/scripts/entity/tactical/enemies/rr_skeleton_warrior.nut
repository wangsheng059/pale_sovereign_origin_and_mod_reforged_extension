this.rr_skeleton_warrior <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonWarrior;
		this.m.Name = "骷髅战士";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_warrior";
	}

	function onInit()
	{
		this.rr_charred_skeleton.onInit();
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 105 : 150;
		b.MeleeSkill = 80;
		b.RangedSkill = 20;
		b.MeleeDefense = 30;
		b.RangedDefense = 10;
		b.ActionPoints = 9;
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_forged");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");
	}

	function assignRandomEquipment()
	{
		this.m.Items.equip(::new("scripts/items/weapons/greatsword"));
		this.m.Items.equip(::new("scripts/items/armor/rf_breastplate_armor"));
		// Шлем принудительно варианта 01 (inventory_rf_sallet_helmet_01) — как Ash-wrap.
		// Тёмный подбой, как у Skull Warrior: Hardened через impersonateHelmet подменяет
		// внешность rf_sallet_helmet на rf_padded_sallet_helmet (светлый стёганый подбой,
		// заметный на открытом черепе). Возвращаем родной VariantString. Без Hardened — no-op.
		local helm = ::new("scripts/items/helmets/rf_sallet_helmet");
		helm.m.VariantString = "rf_sallet_helmet";
		helm.m.Variant = 1; helm.updateVariant();
		this.m.Items.equip(helm);
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
	}
});
