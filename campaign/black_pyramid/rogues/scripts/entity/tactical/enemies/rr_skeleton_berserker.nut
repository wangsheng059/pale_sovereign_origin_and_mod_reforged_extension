// Skeleton Berserker: a black (charred) skeleton axe thrower.
// Two bundles of throwing axes (hand + bag) and a khopesh in the bag for melee.
this.rr_skeleton_berserker <- ::inherit("scripts/entity/tactical/enemies/rr_charred_skeleton", {
	m = {},
	function create()
	{
		this.rr_charred_skeleton.create();
		this.m.Type = ::Const.EntityType.RR_SkeletonBerserker;
		this.m.Name = "骷髅狂战士";
		this.m.ResurrectWithScript = "scripts/entity/tactical/enemies/rr_skeleton_berserker";
		// walks up to throwing range at once (see rr_skeleton_thrower_agent)
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_skeleton_thrower_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.rr_charred_skeleton.onInit();   // base skeleton + black look
		local b = this.m.BaseProperties;
		b.Hitpoints = ::Elemental.enabled() ? 85 : 110;
		b.MeleeSkill = 85;
		b.RangedSkill = 85;
		b.MeleeDefense = 25;
		b.RangedDefense = 10;
		b.ActionPoints = 9;
		this.m.Hitpoints = b.Hitpoints;
		this.m.ActionPoints = b.ActionPoints;
		this.m.CurrentProperties = clone b;
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bags_and_belts");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		// Ветка метания целиком. С Hardened это его ветка Throwable: Hybridization
		// там называется Toolbox (+1 ячейка сумки), Throwing Mastery, Opportunist —
		// Hardened меняет сами скрипты перков, поэтому выдаются те же.
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_hybridization");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_mastery_throwing");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_opportunist");
		// Hardened: настоящая Гибридизация из его стрелковой ветки — раз в ход
		// бесплатная смена топориков на хопеш и обратно.
		::ReforgedRogues.addPerkHD(this, "scripts/skills/perks/perk_hd_hybridization");
	}

	function assignRandomEquipment()
	{
		this.m.Items.equip(::new("scripts/items/weapons/throwing_axe"));
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
			this.m.Items.addToBag(::new("scripts/items/weapons/throwing_axe"));
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
			this.m.Items.addToBag(::new(this.m.IsMiniboss ? "scripts/items/weapons/named/named_khopesh" : "scripts/items/weapons/ancient/khopesh"));
		try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this); } catch (_e) {}
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_skeleton_berserker");
		return true;
	}
});
