// =============================================================================
//  Size-variety overlay — adds vanilla Huge / Tiny traits to a small fraction
//  of Reforged Rogues enemies, for visual + stat variety.
//
//  Per-archetype policy:
//    HUGE-only  (1/30):  Veteran, Deserter, Captain, Northern Ironbreaker, Dark Prior
//    TINY-only  (1/30):  Crossbowman, Stalker, Desert Hawk
//    BOTH       (1/60 huge + 1/60 tiny  →  1/30 total for either): everyone else
//
//  The trait is applied in onSpawned, AFTER equipment is rolled, so a Tiny
//  roll is skipped when the unit ended up holding a two-handed MELEE weapon
//  (BP Augmenteds forbids Tiny + 2H melee — that combo can leave the unit
//  unable to attack). Huge carries no such restriction.
//
//  trait.huge / trait.tiny are vanilla traits: they rescale the tactical
//  sprite and apply the usual stat modifiers (Huge = bulkier/easier to hit,
//  Tiny = smaller/harder to hit). These stack on top of the tuned RR stats.
// =============================================================================

// Map: entity script file (under scripts/entity/tactical/enemies/) → policy.
//   "H" = Huge only, "T" = Tiny only, "B" = both (1/60 each)
::ReforgedRogues.SizeTraitPolicy <- {
	// --- HUGE only (1/30) ---
	rr_bandit_veteran        = "H",
	rr_bandit_deserter       = "H",
	rr_bandit_captain        = "H",
	rr_barbarian_ironbreaker = "H",
	rr_dark_prior            = "H",
	// --- TINY only (1/30) ---
	rr_bandit_crossbowman    = "T",
	rr_bandit_stalker        = "T",
	rr_nomad_desert_hawk     = "T",
	// --- BOTH (1/60 huge + 1/60 tiny) ---
	rr_bandit_duelist        = "B",
	rr_bandit_blade_dancer   = "B",
	rr_bandit_blademaster    = "B",
	rr_bandit_skirmisher     = "B",
	rr_bandit_berserker      = "B",
	rr_nomad_dervish         = "B",
	rr_nomad_sand_stalker    = "B",
	rr_barbarian_axe_hurler  = "B",
	rr_hollow_pilgrim        = "B",
	rr_dark_acolyte          = "B",
	rr_hand_of_mercy         = "B",
	rr_hollow_penitent       = "B",
};

::ReforgedRogues.addHugeTrait <- function( _actor )
{
	local sk = _actor.getSkills();
	if (sk.hasSkill("trait.huge") || sk.hasSkill("trait.tiny")) return;
	::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/traits/huge_trait");
}

::ReforgedRogues.addTinyTrait <- function( _actor )
{
	local sk = _actor.getSkills();
	if (sk.hasSkill("trait.huge") || sk.hasSkill("trait.tiny")) return;

	// Skip Tiny when holding a two-handed MELEE weapon (Augmenteds conflict).
	local mh = _actor.getMainhandItem();
	if (mh != null
		&& mh.isItemType(::Const.Items.ItemType.TwoHanded)
		&& mh.isItemType(::Const.Items.ItemType.MeleeWeapon)
		&& !mh.isItemType(::Const.Items.ItemType.RangedWeapon))
		return;

	::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/traits/tiny_trait");
}

::ReforgedRogues.rollSizeTrait <- function( _actor, _mode )
{
	if (_mode == "H")
	{
		if (::Math.rand(1, 30) == 1) ::ReforgedRogues.addHugeTrait(_actor);
	}
	else if (_mode == "T")
	{
		if (::Math.rand(1, 30) == 1) ::ReforgedRogues.addTinyTrait(_actor);
	}
	else // "B" — 1/60 huge, 1/60 tiny  →  1/30 chance of either
	{
		local r = ::Math.rand(1, 60);
		if (r == 1)      ::ReforgedRogues.addHugeTrait(_actor);
		else if (r == 2) ::ReforgedRogues.addTinyTrait(_actor);
	}
}

// Hook each archetype's onSpawned. `mode` is frozen per iteration via an IIFE
// (see note below) so every hook keeps its own policy letter.
// Squirrel 2.2.4 (движок BB) НЕ поддерживает синтаксис свободных переменных
// `function(...) : (vars)` из Squirrel 3.x. Чтобы заморозить значение `mode`
// на каждой итерации foreach (иначе все замыкания захватят последнее), оборачиваем
// тело в немедленно вызываемую функцию (IIFE): её параметры _scriptName/_mode
// создаются заново на каждый вызов, а вложенные замыкания захватывают их штатно.
foreach (scriptName, mode in ::ReforgedRogues.SizeTraitPolicy)
{
	(function ( _scriptName, _mode )
	{
		::ReforgedRogues.HooksMod.hook(
			"scripts/entity/tactical/enemies/" + _scriptName,
			function(q)
			{
				q.onSpawned = function(__original)
				{
					return function()
					{
						__original();
						::ReforgedRogues.rollSizeTrait(this, _mode);
					};
				};
			}
		);
	})(scriptName, mode);
}

::logInfo("[Reforged Rogues] size overlay active (Huge/Tiny variety: 5 huge-only, 3 tiny-only, 12 both).");
