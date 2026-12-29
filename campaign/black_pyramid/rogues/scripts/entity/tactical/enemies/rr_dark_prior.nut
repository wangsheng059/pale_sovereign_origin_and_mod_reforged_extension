// =============================================================================
//  Dark Prior — Cult of the Hollow Hand, senior rank.
//
//  Appearance : light cloth body + dark cowl or hood. No tattoos.
//  The Prior is recognised only by stillness and the hood.
//
//  Monk Stance : ACTIVE — equipment chosen specifically to stay within limits.
//    Body : linen_tunic (20) or leather_wraps (20)  → conditionMax ≤ 20 ✓
//    Head : dark_cowl  (30) or hood          (30)  → conditionMax ≤ 30 ✓
//
//  All Monk Stance perks activate from turn one.
//  With Resolve 108:
//    Spiritual Armor   → ~43% damage mitigation (0.4%/Resolve, cap 85%)
//    Doctrine of End.  → ~13% additional flat DR + stun immunity
//    Monastery Training → +10 Melee Defense from Stamina (Stamina 148 × 7%)
//                         (v1.5.46: MD now scales with Stamina, not Resolve)
//
//  Static perks:
//    Nimble, Footwork, Rotation, Devastating Strikes
//
//  Conditional (HasAugmenteds):
//    Monastery Training, Ghost Step, Spiritual Armor,
//    Doctrine of Endurance, Woe of Iron (8% armour→HP damage)
//    (no Energy of Qi — the Prior's strength is endurance, not burst)
//
//  Conditional (Hardened):
//    perk_hd_elusive        — root/net immunity after 2+ tiles moved
//    perk_hd_brace_for_impact — −10% HP damage per adjacent enemy after moving
//
//  Champion chance : 25%. HardMax 1 per party.
//
//  Body options (Hardened conditionMax):
//    linen_tunic   → 20  |  leather_wraps → 20
//  Head options (Hardened conditionMax):
//    dark_cowl → 30  |  hood → 30
// =============================================================================

this.rr_dark_prior <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type      = ::Const.EntityType.RR_DarkPrior;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP        = ::Const.Tactical.Actor.RR_DarkPrior.XP;
		this.human.create();
		::ReforgedRogues.setMonkAppearance(this);
		this.m.AIAgent    = ::new("scripts/ai/tactical/agents/rr_monk_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_DarkPrior);
		b.Bravery = 150;   // высокий Resolve (питает монашеские навыки)
		b.MeleeDefense = 38;
		b.RangedDefense = 26;   // база ≥20, вариация по роли
		b.Hitpoints = ::Elemental.enabled() ? 140 : 160;   // элитный монах-стена (Nine Lives ниже)
		b.ActionPoints = 10;   // старший/агрессивный тир
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints    = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		::ReforgedRogues.finishMonkLook(this, true);

		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha   = ::Math.rand(40, 110);

		// Worn, grey-washed cloth
		this.getSprite("armor").Saturation  = 0.50;
		this.getSprite("helmet").Saturation = 0.50;

		// Champion chance — 25%
		// Чемпион — через Variant (mod_reforged_rogues/champions.nut) → makeMiniboss().

		// ── Static perks ──────────────────────────────────────────────────────
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		// ── Cult tier perks (Pilgrim < Acolyte < Mercy/Penitent/Prior) ──
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_recover");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_devastating_strikes");

		// ── Optional: full monk branch — stance active with cloth+cowl ────────
		// --- Full monk kit (always on; strong without relying on BP Augmenteds) ---
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_colossus");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hold_out");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_indomitable");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fortified_mind");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_underdog");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_relentless");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_flow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_gifted");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fast_adaption");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_monk_training");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_qi_energy");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_ghost_step");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_spiritual_armor");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_doctrine_endurance");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hr_woe_of_iron");
		}

		// ── Hardened ──────────────────────────────────────────────────────────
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
		// Полностью голый и татуированный. 25% шанс ритуальной маски —
		// редкий элитный акцент, чтобы выделялись, но не слишком часто.
		if (::Math.rand(1, 100) <= 25) ::ReforgedRogues.equipRitualMask(this);
	}

	function onSpawned()
	{
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_dark_prior");
		return true;
	}
});
