this.rr_skeleton_archer <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_base", {
	m = {},
	function create()
	{
		this.rr_skeleton_base.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonArcher;
		this.m.Name = "骷髅弓箭手";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_archer";
		// Close Combat Archer: keeps shooting in melee range instead of switching weapons.
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_close_archer_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.rr_skeleton_base.onInit();
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 60 : 100;
		b.MeleeSkill = 30;
		b.RangedSkill = 80;
		b.MeleeDefense = 10;
		b.RangedDefense = 15;
		b.ActionPoints = 9;
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bullseye");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bags_and_belts");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_flaming_arrows");
		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_close_combat_archer");
		}
	}

	function assignRandomEquipment()
	{
		local bows = ::MSU.Class.WeightedContainer([[2,"scripts/items/weapons/oriental/composite_bow"],[2,"scripts/items/weapons/war_bow"]]);
		this.m.Items.equip(::new(bows.roll()));
		this.m.Items.equip(::new("scripts/items/ammo/quiver_of_arrows"));
		for (local i = 0; i < 3; i = i + 1) if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag)) this.m.Items.addToBag(::new("scripts/items/ammo/quiver_of_arrows"));
		// Рваная роба с шансом 50% (раньше была всегда).
		if (::Math.rand(1, 100) <= 50 && this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
			this.m.Items.equip(::new("scripts/items/armor/ancient/ancient_ripped_cloth"));   // рваньё a-la Auxiliary
		// Шлем лучник не носит никогда — на всякий случай снимаем, если что-то надело.
		local head = this.m.Items.getItemAtSlot(::Const.ItemSlot.Head);
		if (head != null) this.m.Items.unequip(head);
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
		// Огонь — основной выстрел с дистанции; quick_shot оставляем для выстрела
		// в упор (огнём в упор нельзя). Убираем только дублирующий aimed_shot.
		try { this.getSkills().removeByID("actives.aimed_shot"); } catch (_e) {}
	}
});
