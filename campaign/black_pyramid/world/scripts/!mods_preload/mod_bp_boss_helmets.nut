// ============================================================
// Black Pyramid: boss helmets
//
// Two famed helmets of the Pyramid get a place on human champions
// (the "miniboss" versions of Reforged / Hardened):
//
//   * Light Armet  (armor.head.light_armet) — Swordmaster, Fencer
//       150 durability, -8 weight: fits Reforged's rule for swordmaster
//       champions (light named helmets).
//   * Frog-mouth helm (armor.head.frog_mouth) — Knight, Anointed Knight,
//       Hedge Knight
//       285 durability, -19 weight: as heavy as the named helmets Reforged
//       gives knight champions (265+ / 280+ durability).
//
// After the champion's own makeMiniboss() (Reforged's or Hardened's — this
// hook wraps whichever is final), with Chance % the head item is replaced by
// the new helmet. Regular (non-champion) units are not touched.
//
// No load-order hints and the Late bucket: hints can reshuffle other mods'
// order (see mod_bp_smith), Late runs after Reforged and Hardened.
// ============================================================

::BPBossHelmets <- {
	ID      = "mod_bp_boss_helmets",
	Version = "1.0.0",
	Name    = "黑色金字塔：首领头盔",
	MH      = null,

	// % of champions that get the new helmet instead of their usual one
	Chance  = 25,

	// entity script -> helmet script
	Entities = {
		"scripts/entity/tactical/humans/swordmaster"        : "scripts/items/helmets/named/light_armet_helmet",
		"scripts/entity/tactical/humans/rf_fencer"          : "scripts/items/helmets/named/light_armet_helmet",
		"scripts/entity/tactical/humans/knight"             : "scripts/items/helmets/named/frog_mouth_helmet",
		"scripts/entity/tactical/humans/rf_knight_anointed" : "scripts/items/helmets/named/frog_mouth_helmet",
		"scripts/entity/tactical/humans/hedge_knight"       : "scripts/items/helmets/named/frog_mouth_helmet"
	}
};

::BPBossHelmets.MH <- ::Hooks.register(::BPBossHelmets.ID, ::BPBossHelmets.Version, ::BPBossHelmets.Name);
::BPBossHelmets.MH.require("mod_msu", "mod_reforged");

::BPBossHelmets.equipHelmet <- function( _actor, _helmetScript )
{
	try
	{
		local items = _actor.getItems();
		local old = items.getItemAtSlot(::Const.ItemSlot.Head);
		if (old != null) items.unequip(old);
		items.equip(::new(_helmetScript));
	}
	catch (e)
	{
		::logWarning("BP Boss Helmets: could not equip " + _helmetScript + ": " + e);
	}
};

::BPBossHelmets.MH.queue(function()
{
	foreach (entityScript, helmetScript in ::BPBossHelmets.Entities)
	{
		// IIFE: freeze the helmet for this entity (closures in foreach share the loop variable)
		(function( _entityScript, _helmetScript )
		{
			::BPBossHelmets.MH.hook(_entityScript, function(q) {
				q.makeMiniboss = @(__original) function()
				{
					local ret = __original();
					if (ret && ::Math.rand(1, 100) <= ::BPBossHelmets.Chance)
						::BPBossHelmets.equipHelmet(this, _helmetScript);
					return ret;
				};
			});
		})(entityScript, helmetScript);
	}
	::logInfo("Black Pyramid: Boss Helmets " + ::BPBossHelmets.Version + " loaded.");
}, ::Hooks.QueueBucket.Late);
