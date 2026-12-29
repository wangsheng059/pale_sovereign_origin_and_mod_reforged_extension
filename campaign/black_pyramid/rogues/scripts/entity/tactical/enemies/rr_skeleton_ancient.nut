// Decrepit Skeleton (Ветхий скелет) — чёрный (обгорелый) скелет БЕЗ волос/бород в лёгком
// ancient-снаряжении (уровень Ancient Auxiliary, чуть лучше).
// Внешность и скрытие волос/бород — от rr_charred_skeleton.
this.rr_skeleton_ancient <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonAncient;
		this.m.Name = "衰朽骷髅";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_ancient";
	}

	function onInit()
	{
		this.rr_charred_skeleton.onInit();
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 70 : 90;
		b.MeleeSkill = 65;
		b.MeleeDefense = 25;
		b.RangedDefense = 10;
		b.ActionPoints = 9;
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		// battle_forged / steel_brow / fearsome уже навешивает базовый skeleton (Reforged).
	}

	// Ветхий скелет — лёгкое ancient-снаряжение (как Ancient Auxiliary, чуть лучше): рваньё или
	// древняя кольчуга, иногда двойная кольчуга; простой шлем или без шлема; ветхое оружие.
	// (Раньше роль получала тяжёлые кирасы и чешуйчатые хауберки — это не «ветхий» скелет.)
	function assignRandomEquipment()
	{
		local weapon = ::MSU.Class.WeightedContainer([
			[3, "scripts/items/weapons/ancient/broken_ancient_sword"],
			[3, "scripts/items/weapons/ancient/falx"],
			[2, "scripts/items/weapons/ancient/ancient_sword"],
			[1, "scripts/items/weapons/ancient/broken_bladed_pike"],
		]).roll();
		this.m.Items.equip(::new(weapon));

		// Щит только если руку не занял двуручник (у 2H оффхенд заблокирован).
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand) && ::Math.rand(1, 100) <= 40)
			this.m.Items.equip(::new("scripts/items/shields/ancient/auxiliary_shield"));

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::MSU.Class.WeightedContainer([
				[3, "scripts/items/armor/ancient/ancient_ripped_cloth"],
				[3, "scripts/items/armor/ancient/ancient_mail"],
				[1, "scripts/items/armor/ancient/ancient_double_layer_mail"],
			]).roll();
			this.m.Items.equip(::new(armor));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head) && ::Math.rand(1, 100) <= 65)
			this.m.Items.equip(::new("scripts/items/helmets/ancient/ancient_household_helmet"));

		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
	}
});
