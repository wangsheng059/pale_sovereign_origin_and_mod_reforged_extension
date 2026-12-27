// =============================================================================
//  Dark Acolyte — Cult of the Hollow Hand, junior rank.
//
//  Appearance : randomly naked OR lightly clothed. When clothed, wears items
//  whose conditionMax stays within Monk Stance limits (body ≤20, head ≤30).
//  No tattoos in either variant — the markings are earned later.
//
//  Monk Stance : ALWAYS ACTIVE in both variants.
//    Naked          — conditionMax 0/0, unambiguously active.
//    Clothed        — linen_tunic or leather_wraps (conditionMax 20, exactly
//                     at the ≤20 threshold) + light headwear (≤30).
//                     Stance checks getConditionMax(), not current condition,
//                     so items at exactly the limit pass the check.
//
//  Body armour options used (Hardened conditionMax):
//    linen_tunic    → 20  |  leather_wraps → 20
//  Headwear options used (Hardened conditionMax):
//    headscarf → 20  |  leather_headband → 20  |  hood → 30
//    dark_cowl → 30  |  nomad_head_wrap  → 30
// =============================================================================

this.rr_dark_acolyte <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type      = ::Const.EntityType.RR_DarkAcolyte;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP        = ::Const.Tactical.Actor.RR_DarkAcolyte.XP;
		this.human.create();
		::ReforgedRogues.setMonkAppearance(this);
		this.m.AIAgent    = ::new("scripts/ai/tactical/agents/rr_monk_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_DarkAcolyte);
		b.Bravery = 110;   // высокий Resolve (питает монашеские навыки)
		b.MeleeDefense = 28;
		b.RangedDefense = 22;   // база ≥20, вариация по роли
		b.ActionPoints = 10;   // старший/агрессивный тир
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints    = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		::ReforgedRogues.finishMonkLook(this, true);

		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha   = ::Math.rand(120, 210);

		// Чемпион — через Variant (mod_reforged_rogues/champions.nut) → makeMiniboss().

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		// ── Cult tier perks (Pilgrim < Acolyte < Mercy/Penitent/Prior) ──
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nine_lives");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_dodge");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_steel_brow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rotation");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_recover");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_devastating_strikes");

		// --- Full monk kit (always on; strong without relying on BP Augmenteds) ---
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_coup_de_grace");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_berserk");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_battle_flow");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_backstabber");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fast_adaption");

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_monk_training");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_spiritual_armor");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_ghost_step");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_qi_energy");
		}

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_hd_elusive");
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
		::ReforgedRogues.Champ.make(this, "rr_dark_acolyte");
		return true;
	}
});
