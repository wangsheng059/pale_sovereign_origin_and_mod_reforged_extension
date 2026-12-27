// =============================================================================
//  Hand of Mercy — Cult of the Hollow Hand, healer rank.
//
//  Concept: a monk who has mastered Qi specifically as a healing channel. He
//  rarely leads attacks, preferring to stay among his brothers and patch them
//  up with Laying on Hands. With Resolve 140 he heals 28 HP per cast (20% of
//  his Resolve), removes poisons / bleeds / charm / hex effects, and can
//  cast once per turn. In a long fight he can keep two or three penitents
//  alive that the player thought were finished.
//
//  Stats philosophy:
//    Low Strength of arms (MS 70, Stamina 115) — NOT built for Qi DPS.
//    High Resolve (140) — drives the heal amount and Spiritual Armor.
//    Good defenses — wants to survive long enough to heal multiple times.
//
//  Appearance : light cloth + dark cowl / hood. Resembles a Dark Prior at
//  first glance — the player will only realize he was the healer when his
//  brothers refuse to stay dead. Intended visual ambiguity.
//
//  Monk Stance : ACTIVE — equipment chosen to stay within stance limits.
//    Body : linen_tunic (20) or leather_wraps (20)  → conditionMax ≤ 20 ✓
//    Head : dark_cowl (30) or hood (30)             → conditionMax ≤ 30 ✓
//
//  Static perks:
//    Nimble                  — required for all monks
//    Footwork, Rotation      — cheap mobility with Ghost Step
//    Recover                 — improved Recover; needed because Qi adds
//                              +3 fat per attack and Laying on Hands costs
//                              40 fat per cast
//
//  Conditional (HasAugmenteds):
//    Monastery Training      — gate perk
//    Ghost Step              — Rotation/Footwork at 0 fat / 2 AP
//    Spiritual Armor         — at Resolve 140 ≈ 56% HP damage reduction
//    Energy of Qi            — GRANTS Laying on Hands skill. Qi bonus damage
//                              is small here because Stamina is intentionally
//                              low — he's not a DPS monk.
//
//  Conditional (Hardened):
//    perk_hd_elusive         — root/net immunity after 2+ tiles moved
//
//  AI: rr_monk_healer_agent — registers ai_rr_use_laying_on_hands behavior
//      with high priority (Score 600..1500 depending on wound severity).
//      When a wounded ally is adjacent, the heal preempts any attack.
//      Otherwise the healer fights normally with the standard monk profile.
//
//  Champion chance : 18%. HardMax 2 per party.
// =============================================================================

this.rr_hand_of_mercy <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type      = ::Const.EntityType.RR_HandOfMercy;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP        = ::Const.Tactical.Actor.RR_HandOfMercy.XP;
		this.human.create();
		::ReforgedRogues.setMonkAppearance(this);
		this.m.AIAgent    = ::new("scripts/ai/tactical/agents/rr_monk_healer_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_HandOfMercy);
		b.Bravery = 140;   // высокий Resolve (питает монашеские навыки)
		b.MeleeDefense = 28;
		b.RangedDefense = 28;   // база ≥20, вариация по роли
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints    = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		::ReforgedRogues.finishMonkLook(this, false);

		this.getSprite("socket").setBrush("bust_base_bandits");

		// Lighter dust — he travels with the elite
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha   = ::Math.rand(60, 130);

		// Slightly washed-out colours — softer than the Prior
		this.getSprite("armor").Saturation  = 0.65;
		this.getSprite("helmet").Saturation = 0.65;

		// Чемпион — через Variant (mod_reforged_rogues/champions.nut) → makeMiniboss().

		// ── Static perks ──────────────────────────────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		// ── Cult tier perks (Pilgrim < Acolyte < Mercy/Penitent/Prior) ──
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_underdog");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_recover");

		// ── Optional: monk branch focused on Qi for the Laying on Hands grant ─
		// --- Full monk kit (always on; strong without relying on BP Augmenteds) ---
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_colossus");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fortified_mind");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hold_out");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_anticipation");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_monk_training");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_ghost_step");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_spiritual_armor");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_qi_energy");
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
		// Роба всегда (10–20); головной убор с шансом 0% (10–30).
		::ReforgedRogues.equipMonkGarb(this, 0);
	}

	function onSpawned()
	{
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_hand_of_mercy");
		return true;
	}
});
