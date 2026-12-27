// =============================================================================
//  Reforged Rogues — champions (minibosses)
//
//  1) Variant: lets the vanilla champion roll happen for the listed troops
//     (Variant 0 = never a champion; the higher, the more often).
//  2) ::ReforgedRogues.Champ.make(_actor, _key) is called from each unit's
//     makeMiniboss(). makeMiniboss runs BEFORE assignRandomEquipment, so the
//     items put on here fill their slots and the unit's own rolls skip them
//     (they all check hasEmptySlot).
//
//  Named weapons are found through m.BaseItemScript of every named weapon the
//  game knows (::Const.Items.NamedWeapons), so "the named version of a hatchet"
//  works for any weapon that has one. If none of a unit's weapons has a named
//  version, the unit gets a named armor or helmet of its region instead.
// =============================================================================

::ReforgedRogues.Champ <- {
	NamedByBase = null,   // base weapon script -> [named scripts]

	// troop key -> Variant
	Variants = {
		RR_BanditCaptain        = 3,
		RR_BanditBlademaster    = 2,
		RR_BanditBerserker      = 2,
		RR_BanditVeteran        = 1,
		RR_BanditDuelist        = 1,
		RR_BanditCrossbowman    = 1,
		RR_BanditStalker        = 1,
		RR_NomadDervish         = 1,
		RR_NomadDesertHawk      = 1,
		RR_BarbarianIronbreaker = 2,
		RR_HandOfMercy          = 1,
		RR_DarkAcolyte          = 1,
		RR_DarkPrior            = 2,
		RR_SkeletonChief        = 2,
		RR_SkeletonExecutioner  = 1,
		RR_SkeletonSkullWarrior = 1,
		RR_SkeletonBerserker    = 1,
		RR_SkeletonAsh          = 1,
	},

	// Blademaster champion: chance to be Huge with two greatswords (needs BP Augmenteds)
	BlademasterHugeChance = 50,
};

foreach (key, variant in ::ReforgedRogues.Champ.Variants)
{
	if (key in ::Const.World.Spawn.Troops) ::Const.World.Spawn.Troops[key].Variant = variant;
	else ::logWarning("[Reforged Rogues] 冠军机制：未找到单位 " + key + " not found");
}

// ---------------------------------------------------------------------------
//  Helpers
// ---------------------------------------------------------------------------
::ReforgedRogues.Champ.buildNamedMap <- function()
{
	::ReforgedRogues.Champ.NamedByBase = {};
	local list = [];
	try { list = ::Const.Items.NamedWeapons; } catch (e) {}
	foreach (s in list)
	{
		local script = s;
		if (script.find("scripts/items/") != 0) script = "scripts/items/" + script;
		try {
			local it = ::new(script);
			local baseScript = null;
			try { baseScript = it.m.BaseItemScript; } catch (e2) {}
			if (baseScript != null)
			{
				if (!(baseScript in ::ReforgedRogues.Champ.NamedByBase)) ::ReforgedRogues.Champ.NamedByBase[baseScript] <- [];
				::ReforgedRogues.Champ.NamedByBase[baseScript].push(script);
			}
		} catch (e) {}
	}
};

// Named versions of the given base weapons (all of them, one list).
::ReforgedRogues.Champ.namedFor <- function( _bases )
{
	if (::ReforgedRogues.Champ.NamedByBase == null) ::ReforgedRogues.Champ.buildNamedMap();
	local ret = [];
	foreach (b in _bases)
		if (b in ::ReforgedRogues.Champ.NamedByBase)
			foreach (n in ::ReforgedRogues.Champ.NamedByBase[b]) ret.push(n);
	return ret;
};

::ReforgedRogues.Champ.equip <- function( _actor, _script )
{
	try {
		return _actor.m.Items.equip(::new(_script));
	} catch (e) {
		::logWarning("[Reforged Rogues] 未找到冠军装备：" + _script);
		return false;
	}
};

// Puts a random named version of one of _bases in the main hand. false if none exists.
::ReforgedRogues.Champ.equipNamedWeapon <- function( _actor, _bases )
{
	if (!_actor.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand)) return false;
	local pool = ::ReforgedRogues.Champ.namedFor(_bases);
	if (pool.len() == 0) return false;
	return ::ReforgedRogues.Champ.equip(_actor, pool[::Math.rand(0, pool.len() - 1)]);
};

// Named body armor or helmet (50/50) of a region: "Northern", "Southern", "Barbarian".
::ReforgedRogues.Champ.equipNamedArmor <- function( _actor, _region )
{
	local order = ::Math.rand(1, 2) == 1 ? [["Armor", ::Const.ItemSlot.Body], ["Helmet", ::Const.ItemSlot.Head]]
	                                       : [["Helmet", ::Const.ItemSlot.Head], ["Armor", ::Const.ItemSlot.Body]];
	foreach (o in order)
	{
		if (!_actor.m.Items.hasEmptySlot(o[1])) continue;
		local script = null;
		try {
			local tableName = "Named" + o[0] + _region;
			if (tableName in ::Reforged.ItemTable) script = ::Reforged.ItemTable[tableName].roll();
		} catch (e) {}
		if (script != null && ::ReforgedRogues.Champ.equip(_actor, script)) return true;
	}
	return false;
};

// Named weapon if one exists, otherwise named armor or helmet.
::ReforgedRogues.Champ.equipNamedWeaponOrArmor <- function( _actor, _bases, _region )
{
	if (::ReforgedRogues.Champ.equipNamedWeapon(_actor, _bases)) return;
	::ReforgedRogues.Champ.equipNamedArmor(_actor, _region);
};

::ReforgedRogues.Champ.addPerks <- function( _actor, _perks )
{
	foreach (p in _perks) ::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/perks/" + p);
};

// Indomitable with its own AI (ai_rr_indomitable). _mode:
//   "threat"  — used first thing when surrounded (2+ adjacent enemies) or hit since the last turn
//   "half_hp" — used only once Hitpoints are at 50% or less, then the turn goes on as usual
// The vanilla Indomitable behavior is switched off for this actor, so only these rules apply.
::ReforgedRogues.Champ.addIndomitable <- function( _actor, _mode )
{
	::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/perks/perk_indomitable");
	_actor.getFlags().set("RR_IndomitableMode", _mode);
	if (!("RRIndomitable" in ::Const.AI.Behavior.ID)) return;
	try {
		local agent = _actor.getAIAgent();
		::ReforgedRogues.padBehaviorMult(agent.m.Properties);
		if ("Indomitable" in ::Const.AI.Behavior.ID)
			agent.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Indomitable] = 0.0;
		agent.addBehavior(::new("scripts/ai/tactical/behaviors/ai_rr_indomitable"));
	} catch (e) {
		::logWarning("[Reforged Rogues] 冠军不屈 AI 出错：" + e);
	}
};

// ---------------------------------------------------------------------------
//  Per-unit champions (key = entity script name)
// ---------------------------------------------------------------------------
::ReforgedRogues.Champ.Specs <- {
	rr_bandit_captain = function( _e ) {
		// named one-handed weapon or named shield
		local done = false;
		if (::Math.rand(1, 2) == 1)
			done = ::ReforgedRogues.Champ.equipNamedWeapon(_e, [
				"scripts/items/weapons/arming_sword", "scripts/items/weapons/military_pick",
				"scripts/items/weapons/warhammer", "scripts/items/weapons/fighting_axe",
				"scripts/items/weapons/winged_mace"]);
		if (!done)
		{
			local shields = [];
			try { foreach (s in ::Const.Items.NamedShields) if (s.find("oriental") == null && s.find("southern") == null) shields.push(s); } catch (e) {}
			if (shields.len() > 0) done = ::ReforgedRogues.Champ.equip(_e, "scripts/items/" + shields[::Math.rand(0, shields.len() - 1)]);
		}
		if (!done) ::ReforgedRogues.Champ.equipNamedArmor(_e, "Northern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_inspiring_presence", "perk_battle_forged"]);
	},

	rr_bandit_blademaster = function( _e ) {
		local huge = ::ReforgedRogues.HasAugmenteds
			&& _e.getSkills().hasSkill("perk.bp_aug.two_weapon_fighter")
			&& !_e.getSkills().hasSkill("trait.tiny")
			&& ::Math.rand(1, 100) <= ::ReforgedRogues.Champ.BlademasterHugeChance;
		if (huge)
		{
			// Huge: two greatswords (BP Augmenteds lets a Huge Two-Weapon Fighter hold a 2H in the off hand),
			// the one in the main hand is named.
			::ReforgedRogues.addHugeTrait(_e);
			if (_e.getSkills().hasSkill("trait.huge"))
			{
				local named = ::ReforgedRogues.Champ.namedFor(["scripts/items/weapons/greatsword"]);
				::ReforgedRogues.Champ.equip(_e, named.len() > 0 ? named[::Math.rand(0, named.len() - 1)] : "scripts/items/weapons/named/named_greatsword");
				::ReforgedRogues.Champ.equip(_e, "scripts/items/weapons/greatsword");
			}
			else huge = false;
		}
		if (!huge)
		{
			::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
				"scripts/items/weapons/arming_sword", "scripts/items/weapons/military_pick",
				"scripts/items/weapons/warhammer", "scripts/items/weapons/fighting_axe",
				"scripts/items/weapons/winged_mace", "scripts/items/weapons/morning_star"], "Northern");
		}
		::ReforgedRogues.Champ.addPerks(_e, ["perk_battle_forged", "perk_steel_brow"]);
	},

	rr_bandit_berserker = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/barbarians/two_handed_spiked_mace",
			"scripts/items/weapons/barbarians/skull_hammer"], "Barbarian");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_indomitable", "perk_fearsome"]);
	},

	rr_bandit_veteran = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/greatsword", "scripts/items/weapons/two_handed_mace",
			"scripts/items/weapons/two_handed_hammer", "scripts/items/weapons/greataxe",
			"scripts/items/weapons/two_handed_flail", "scripts/items/weapons/longaxe",
			"scripts/items/weapons/polehammer", "scripts/items/weapons/warbrand"], "Northern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_battle_forged", "perk_reach_advantage"]);
	},

	rr_bandit_duelist = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/arming_sword", "scripts/items/weapons/falchion",
			"scripts/items/weapons/noble_sword"], "Northern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_relentless", "perk_nine_lives"]);
	},

	rr_bandit_crossbowman = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/heavy_crossbow", "scripts/items/weapons/crossbow"], "Northern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_head_hunter"]);
	},

	rr_bandit_stalker = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/rondel_dagger", "scripts/items/weapons/oriental/qatal_dagger"], "Northern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_relentless"]);
	},

	rr_nomad_dervish = function( _e ) {
		if (!::ReforgedRogues.Champ.equip(_e, "scripts/items/weapons/named/named_shamshir"))
			::ReforgedRogues.Champ.equipNamedArmor(_e, "Southern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_nine_lives", "perk_relentless"]);
	},

	rr_nomad_desert_hawk = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/oriental/composite_bow", "scripts/items/weapons/short_bow"], "Southern");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_head_hunter"]);
	},

	rr_barbarian_ironbreaker = function( _e ) {
		::ReforgedRogues.Champ.equipNamedWeaponOrArmor(_e, [
			"scripts/items/weapons/barbarians/heavy_rusty_axe", "scripts/items/weapons/barbarians/rusty_warblade",
			"scripts/items/weapons/barbarians/antler_cleaver", "scripts/items/weapons/greataxe",
			"scripts/items/weapons/two_handed_hammer"], "Barbarian");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_indomitable", "perk_battle_forged"]);
	},

	// Monks: no items (Monk Stance needs light gear) — perks only.
	rr_hand_of_mercy = function( _e ) {
		::ReforgedRogues.Champ.addIndomitable(_e, "threat");
	},

	rr_dark_acolyte = function( _e ) {
		::ReforgedRogues.Champ.addPerks(_e, ["perk_nine_lives", "perk_steel_brow"]);
	},

	rr_dark_prior = function( _e ) {
		::ReforgedRogues.Champ.addIndomitable(_e, "half_hp");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_fearsome", "perk_inspiring_presence"]);
	},

	// Skeletons: their items are set in their own assignRandomEquipment (checks m.IsMiniboss).
	rr_skeleton_chief = function( _e ) {
		::ReforgedRogues.Champ.addIndomitable(_e, "threat");
		::ReforgedRogues.Champ.addPerks(_e, ["perk_fearsome"]);
		// Adrenaline: the skill carries its AI behavior, used the way barbarians use it.
		::ReforgedRogues.tryAddPerk(_e, "scripts/skills/actives/adrenaline_skill");
	},

	rr_skeleton_executioner = function( _e ) {
		::ReforgedRogues.Champ.addPerks(_e, ["perk_head_hunter"]);
	},

	rr_skeleton_skullwarrior = function( _e ) {
		::ReforgedRogues.Champ.addPerks(_e, ["perk_fearsome"]);
	},

	rr_skeleton_berserker = function( _e ) {
		::ReforgedRogues.Champ.addPerks(_e, ["perk_relentless"]);
	},

	rr_skeleton_ash = function( _e ) {
		::ReforgedRogues.Champ.addPerks(_e, ["perk_head_hunter"]);
	},
};

::ReforgedRogues.Champ.make <- function( _actor, _key )
{
	if (!(_key in ::ReforgedRogues.Champ.Specs)) return;
	try {
		::ReforgedRogues.Champ.Specs[_key](_actor);
	} catch (e) {
		::logWarning("[Reforged Rogues] 冠军单位 " + _key + ": " + e);
	}
};

// Light white southern head wrap (look variant 12) — Ash champion.
::ReforgedRogues.Champ.equipAshWrap <- function( _actor )
{
	if (!_actor.m.Items.hasEmptySlot(::Const.ItemSlot.Head)) return;
	local h = null;
	foreach (s in ["scripts/items/helmets/oriental/southern_head_wrap", "scripts/items/helmets/southern_head_wrap"])
	{
		if (h != null) continue;
		try { h = ::new(s); } catch (e) { h = null; }
	}
	if (h == null) return;
	h.m.Variant = 12;
	h.updateVariant();
	_actor.m.Items.equip(h);
};

::logInfo("[Reforged Rogues] 冠军机制已启用（18种敌人类型可成为冠军）。");
