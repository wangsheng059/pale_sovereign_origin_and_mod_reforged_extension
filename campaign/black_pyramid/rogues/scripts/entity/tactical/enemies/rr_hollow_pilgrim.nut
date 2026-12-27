// =============================================================================
//  Hollow Pilgrim — Cult of the Hollow Hand, novice rank.
//
//  Concept: the cult's foot-soldiers. Recent converts, no markings. They
//  appear in numbers (HardMax 4 per party) and serve as a buffer around the
//  elite ranks. They know the same monk techniques as their elders, but have
//  the frailest bodies and none of the tougher cult perks.
//
//  Appearance : always clothed in tattered cloth + simple cover. Heavy road
//  grime. No tattoos (not yet earned).
//
//  Monk Stance : ACTIVE — equipment chosen to stay within stance limits.
//    Body : tattered_sackcloth (conditionMax 10) or linen_tunic (20)
//    Head : 60% bare-headed, 40% headscarf / hood / nomad_head_wrap (≤30)
//
//  Static perks:
//    Nimble                  — required: every monk in this faction has it
//    Footwork                — minor mobility for repositioning
//    Recover                 — improved Recover skill; vanilla ai_recover
//                              behavior uses it automatically when fatigued
//    Fast Adaptation         — accuracy builds up after misses
//
//  Conditional (HasAugmenteds) — the full monk technique set, same as every
//  other cult rank (without it unarmed monks are too weak):
//    Monastery Training      — passive Monk Stance benefits (MD from stamina,
//                              RD from initiative, 40% unarmed follow-up,
//                              reach scaling)
//    Energy of Qi            — Qi resource for monk skills
//    Spiritual Armor         — Resolve-based protection
//    Ghost Step              — evasive repositioning
//  The Pilgrim stays the weakest rank through stats (80 HP, MD 10, RD 5,
//  Resolve 75) and by having only Nimble from the cult tier perks.
//
//  Conditional (Hardened):
//    perk_hd_elusive         — root/net immunity after 2+ tiles moved
//
//  AI: rr_monk_agent (low-HP preference + armor-poor preference + slightly
//      more defensive than vanilla bandit).
//
//  Champion chance : 5% (these are not the cult's chosen).
// =============================================================================

this.rr_hollow_pilgrim <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type      = ::Const.EntityType.RR_HollowPilgrim;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP        = ::Const.Tactical.Actor.RR_HollowPilgrim.XP;
		this.human.create();
		::ReforgedRogues.setMonkAppearance(this);
		this.m.AIAgent    = ::new("scripts/ai/tactical/agents/rr_monk_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_HollowPilgrim);
		b.Bravery = 75;   // слабый послушник — намеренно хлипкий, не считается счётчиком элиты
		b.MeleeDefense = 10;
		b.RangedDefense = 5;
		b.Hitpoints = 80;
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints    = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		::ReforgedRogues.finishMonkLook(this, false);

		this.getSprite("socket").setBrush("bust_base_bandits");

		// Heavy road grime — pilgrims wander for months
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha   = ::Math.rand(180, 240);

		// Чемпион — через Variant (mod_reforged_rogues/champions.nut) → makeMiniboss().

		// ── Static perks ──────────────────────────────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_recover");

		// Tier: самый слабый — из набора культа только Nimble (без Colossus/Dodge/Steel Brow/Nine Lives/Underdog).
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fast_adaption");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_monk_training");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_qi_energy");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_spiritual_armor");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_ghost_step");
		}

		// ── Hardened ──────────────────────────────────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hd_elusive");
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Роба всегда (10–20); головной убор с шансом 50% (10–30).
		::ReforgedRogues.equipMonkGarb(this, 50);
	}

	function onSpawned()
	{
	}
});
