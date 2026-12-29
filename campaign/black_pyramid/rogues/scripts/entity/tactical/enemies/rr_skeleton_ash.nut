this.rr_skeleton_ash <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonAsh;
		this.m.Name = "灰烬";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_ash";
		// Close Combat Archer: keeps shooting in melee range instead of switching weapons.
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_close_archer_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.rr_charred_skeleton.onInit();
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 90 : 130;
        if (::Elemental.enabled()) this.getSkills().add(::new("scripts/skills/racial/fh_embers"));
		b.MeleeSkill = 30;
		b.RangedSkill = 95;
		b.MeleeDefense = 10;
		b.RangedDefense = 20;
		b.ActionPoints = 15;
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
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
		if (::Math.rand(1, 100) <= 30)   // 30%: рваньё a-la Auxiliary
			this.m.Items.equip(::new("scripts/items/armor/ancient/ancient_ripped_cloth"));
		local head = this.m.Items.getItemAtSlot(::Const.ItemSlot.Head);   // шлем Пеплу не нужен
		if (head != null) this.m.Items.unequip(head);
		if (this.m.IsMiniboss) ::ReforgedRogues.Champ.equipAshWrap(this);   // champion: light white southern head wrap
		// Огонь — основной выстрел с дистанции; quick_shot оставляем для выстрела
		// в упор (огнём в упор нельзя). Убираем только дублирующий aimed_shot.
		try { this.getSkills().removeByID("actives.aimed_shot"); } catch (_e) {}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_skeleton_ash");
		return true;
	}
});
