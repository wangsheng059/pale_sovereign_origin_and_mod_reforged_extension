// =============================================================================
//  Hollow Penitent — Cult of the Hollow Hand, ascetic rank.
//
//  Appearance : naked, heavily tattooed (wildmen bust enables tattoo sprites).
//  Has shed everything. The markings record every discipline act.
//
//  Monk Stance : ALWAYS ACTIVE.
//
//  Static perks:
//    Nimble             — maximum efficiency with zero armour
//    Footwork           — zeroed by Ghost Step; kept for coherence
//    Rotation           — chains to Ghost Step (0 fat, 2 AP)
//    Devastating Strikes — injures on every unarmed hit
//
//  Conditional (HasAugmenteds) — full monk branch:
//    Monastery Training  — 7% remaining-Stamina → Melee Defense,
//                          6% Initiative → Ranged Defense,
//                          50% unarmed follow-up, +1 reach per landed punch,
//                          no Naked penalty.
//                          (v1.5.46: Resolve no longer fuels MD; Stamina does.)
//    Ghost Step          — Rotation/Footwork 0 fat / 2 AP; +5% Init→Def
//    Spiritual Armor     — 0.4% damage reduction per Resolve, cap 85%
//                          (Resolve 95 → ~38% flat mitigation in stance)
//    Energy of Qi        — armour-bypassing HP bonus (20-28% of remaining
//                          Stamina, capped at +30); 75% follow-up;
//                          10% chain strike; Laying on Hands; +3 fat/strike
//    Woe of Iron         — 8% of target's current armour as bonus HP damage
//
//  Conditional (Hardened):
//    perk_hd_elusive        — immune to root/net after 2+ tiles moved
//    perk_hd_brace_for_impact — −10% HP damage per adjacent enemy after moving
//                              (up to −50% at 5 stacks)
//
//  Champion chance : 20%
// =============================================================================

this.rr_hollow_penitent <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type      = ::Const.EntityType.RR_HollowPenitent;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP        = ::Const.Tactical.Actor.RR_HollowPenitent.XP;
		this.human.create();
		::ReforgedRogues.setMonkAppearance(this);
		this.m.AIAgent    = ::new("scripts/ai/tactical/agents/rr_monk_battle_healer_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_HollowPenitent);
		b.Bravery = 120;   // высокий Resolve (питает монашеские навыки)
		b.MeleeDefense = 32;
		b.RangedDefense = 24;   // база ≥20, вариация по роли
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints    = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		::ReforgedRogues.finishMonkLook(this, false);

		// Wildmen bust — required for the tattoo sprite system
		this.getSprite("socket").setBrush("bust_base_bandits");

		// Ritual tattoos — dense, covering most of the body
		local tattooNums = [3, 4, 5, 6];
		local bodyBrush  = this.getSprite("body").getBrush().Name;
		local tattooBody = this.getSprite("tattoo_body");
		tattooBody.setBrush("tattoo_0" + ::MSU.Array.rand(tattooNums) + "_" + bodyBrush);
		tattooBody.Visible = true;

		// Head tattoo — 80% chance (these are fully devoted)
		if (::Math.rand(1, 100) <= 80)
		{
			local tattooHead = this.getSprite("tattoo_head");
			tattooHead.setBrush("tattoo_0" + ::MSU.Array.rand(tattooNums) + "_head");
			tattooHead.Visible = true;
		}

		// Heavy road grime
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha   = ::Math.rand(160, 255);

		// Champion chance — 20%
		// Чемпион — через Variant (mod_reforged_rogues/champions.nut) → makeMiniboss().

		// ── Static perks ──────────────────────────────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		// ── Cult tier perks (Pilgrim < Acolyte < Mercy/Penitent/Prior) ──
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_underdog");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_recover");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_devastating_strikes");

		// ── Optional: full monk branch + Woe of Iron ──────────────────────────
		// --- Full monk kit (always on; strong without relying on BP Augmenteds) ---
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_colossus");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_flow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hold_out");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fortified_mind");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_gifted");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_monk_training");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_ghost_step");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_spiritual_armor");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_qi_energy");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hr_woe_of_iron");
		}

		// ── Hardened: post-movement reaction perks ────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hd_elusive");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hd_brace_for_impact");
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
		// No weapon — skip mastery assignment.
	}
});
