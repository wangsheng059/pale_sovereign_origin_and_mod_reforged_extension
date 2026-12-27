local mod = ::BP_Augmenteds_rf <- {
	ID = "mod_bp_augmenteds_rf"
	Name = "BP额外特技（Reforged）"
	Version = "1.6.10"
};

::mods_registerMod(mod.ID, mod.Version, mod.Name);

// -----------------------------------------------------------------------------
// Direct HP damage that respects the vanilla "cheat death" rules.
// Code that lowers HP by hand (setHitpoints / kill) skips actor.onDamageReceived,
// and with it the Lorekeeper potion and Nine Lives. This helper repeats exactly
// what onDamageReceived does at 0 HP (same frame check), plus IsAbleToDie.
// Returns true if the target is at 0 HP (killed, or left at 0 for the caller
// to kill when _noKill is true).
// -----------------------------------------------------------------------------
::BP_applyDirectHPDamage <- function( _target, _dmg, _killer = null, _skill = null, _fatality = null, _noKill = false )
{
	if (_target == null || _dmg <= 0) return false;
	if (!_target.isAlive() || _target.isDying()) return false;
	if (_fatality == null) _fatality = ::Const.FatalityType.None;

	local hp = _target.getHitpoints() - _dmg;
	if (hp > 0) { _target.setHitpoints(hp); return false; }

	try { if (!_target.isAbleToDie()) { _target.setHitpoints(1); return false; } } catch (e) {}

	local skills = _target.getSkills();
	local lk = skills.getSkillByID("effects.lorekeeper_potion");
	if (lk != null && (!lk.isSpent() || lk.getLastFrameUsed() == ::Time.getFrame()))
	{
		skills.removeByType(::Const.SkillType.DamageOverTime);
		_target.setHitpoints(_target.getHitpointsMax());
		lk.setSpent(true);
		::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(_target) + "被博学者的力量复活！");
		return false;
	}
	local nl = skills.getSkillByID("perk.nine_lives");
	if (nl != null && (!nl.isSpent() || nl.getLastFrameUsed() == ::Time.getFrame()))
	{
		skills.removeByType(::Const.SkillType.DamageOverTime);
		_target.setHitpoints(::Math.rand(11, 15));
		nl.setSpent(true);
		::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(_target) + "触发了九命，死里逃生！");
		return false;
	}

	_target.setHitpoints(0);
	if (_noKill) return true;
	try { _target.kill(_killer, _skill, _fatality); }
	catch (e) { ::logError("[BP] kill() failed: " + e); }
	return true;
};

// Queue after Reforged, DPF and stdlib - ensures ::Const.Perks exists and
// ::DynamicPerks is ready by the time our code runs.
::mods_queue(mod.ID, "stdlib, >mod_reforged, >mod_dynamic_perks", function() {

	// -----------------------------------------------------------------------------------------
	// 1. Register our six perks into ::Const.Perks.LookupMap.
	//    We do this INLINE (not in a scripts/config/*.nut file) because BB's preload.nut
	//    auto-scans scripts/config/ before ::Const.Perks exists, which would crash.
	// -----------------------------------------------------------------------------------------
	local function green( _text ) { return ::Const.UI.getColorized(_text + "", ::Const.UI.Color.PositiveValue); }
	local function red( _text )   { return ::Const.UI.getColorized(_text + "", ::Const.UI.Color.NegativeValue); }

	local function registerPerk( _perk )
	{
		_perk.Row <- 0;                    // unused by DPF, kept for vanilla UI compatibility
		_perk.Unlocks <- 0;                // same
		_perk.Description <- _perk.Tooltip;
		::Const.Perks.LookupMap[_perk.ID] <- _perk;
	}

	registerPerk({
		ID = "perk.bp_aug.quick"
		Script = "scripts/skills/perks/perk_bp_aug_quick"
		Name = "迅捷"
		Tooltip = "天生敏捷。主动值上限提高+10%（在疲劳惩罚生效前计算）。"
		Icon = "ui/perks/BP_Augmenteds/perk_560.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_560_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.ahead_of_the_curve"
		Script = "scripts/skills/perks/perk_bp_aug_ahead_of_the_curve"
		Name = "先发制人"
		Tooltip = "有时，取胜的最佳方式就是先发制人。获得相当于当前主动值10%的额外近战技能和远程技能，两项加成各自最高为+20。加成会随战斗中的当前主动值变化，并随着疲劳累积而降低。"
		Icon = "ui/perks/BP_Augmenteds/perk_561.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_561_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.poke_and_kite"
		Script = "scripts/skills/perks/perk_bp_aug_poke_and_kite"
		Name = "刺击游走"
		Tooltip = "利用主动优势造成更高伤害。获得相当于当前主动值8%的额外最低与最高伤害，最高加成+15。加成会随战斗中的当前主动值变化，并随着疲劳累积而降低。"
		Icon = "ui/perks/BP_Augmenteds/perk_562.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_562_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.doctrine_endurance"
		Script = "scripts/skills/perks/perk_bp_aug_doctrine_endurance"
		Name = "坚忍教义"
		Tooltip = "信念是抵御痛苦的良药。额外获得相当于当前决心12%的生命伤害与护甲伤害减免。并且免疫击晕。"
		Icon = "ui/perks/BP_Augmenteds/perk_563.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_563_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.close_combat_archer"
		Script = "scripts/skills/perks/perk_bp_aug_close_combat_archer"
		Name = "近战弓手"
		Tooltip = "娴熟的弓手即使陷入近身混战，也能闪避攻击并用弓反击。弓可以在被敌人近战接敌时使用，弩不适用。当持近战武器的敌人相邻并威胁你时，你的远程技能降低10点，直到威胁解除（敌人被击晕、逃跑或无法继续接战也会解除）。"
		Icon = "ui/perks/BP_Augmenteds/perk_564.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_564_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.shadow_reaper"
		Script = "scripts/skills/perks/perk_bp_aug_shadow_reaper"
		Name = "暗影收割者"
		Tooltip = "如幽灵般穿梭于黑暗之间。夜间战斗时，近战技能、远程技能、最大主动值和决心提高10%，每回合额外恢复3点疲劳。"
		Icon = "ui/perks/BP_Augmenteds/perk_565.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_565_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.disguise_master"
		Script = "scripts/skills/perks/perk_bp_aug_disguise_master"
		Name = "伪装大师"
		Tooltip = "获得主动技能“伪装”。只要3格内没有敌人，就可以随时激活，使自己融入周围地形。距离敌人超过2格时，敌人无法发现你，也不会攻击你；敌人进入2格以内必定发现你。攻击（无论命中与否）或受到伤害都会立刻解除伪装。脱离伪装后的首次攻击伤害提高40%。若同时拥有“暗影收割者”，敌人的发现距离缩短至1格。"
		Icon = "ui/perks/BP_Augmenteds/perk_580.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_580_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.body_fortress"
		Script = "scripts/skills/perks/perk_bp_aug_body_fortress"
		Name = "肉体堡垒"
		Tooltip = "强健的体魄会削弱穿透身体护甲的伤害。每点当前生命值使穿透护甲的生命伤害降低0.14%，最高减免20%（143点生命值时达到上限）。效果依据当前生命值而非最大生命值计算；受伤后减伤也会降低。示例：70生命值减伤10%，100为14%，120为17%，140为20%。与其他伤害减免以乘算方式叠加。"
		Icon = "ui/perks/BP_Augmenteds/perk_574.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_574_sw.png"
		verifyPrerequisites = function( _player, _tooltip )
		{
			// Hard-gate: must own Brawny to pick this.
			// NOTE (v1.5.85): a brief v1.5.84 experiment moved this gate to
			// perk.colossus on the theory that two gated perks in one branch
			// caused the purchase bug. That theory was wrong — the real cause was
			// an unguarded _properties access in body_fortress.onUpdate (fixed in
			// the perk script). Gate restored to the original Brawny.
			if (_player.getSkills().hasSkill("perk.brawny")) return true;
			_tooltip.push({
				id = 3,
				type = "hint",
				icon = "ui/icons/icon_locked.png",
				text = "需要特技：[color=" + ::Const.UI.Color.NegativeValue + "]强健体魄[/color]"
			});
			return false;
		}
	});

	registerPerk({
		ID = "perk.bp_aug.tactician"
		Script = "scripts/skills/perks/perk_bp_aug_tactician"
		Name = "战术家"
		Tooltip = "有些人只是战斗，而有些人真正精于战斗。士气处于自信状态时，每闪避一次敌方攻击（近战或远程）获得3层；每被敌方攻击命中一次失去4层。每层使当前装备武器的最低和最高伤害各提高1%，最多提高40%。战斗结束时层数清零；士气低于自信时也会立即清零。"
		Icon = "ui/perks/BP_Augmenteds/perk_579.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_579_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.last_chance"
		Script = "scripts/skills/perks/perk_bp_aug_last_chance"
		Name = "最后机会"
		Tooltip = "处境越糟，你反而越冷静。当别人视野收窄、双手发抖时，你的双手却愈发稳健。\n\n"
			+ "当生命值低于" + green("45%") + "时，每比该阈值少1点生命值，就获得" + green("+1近战防御") + "和" + green("+1远程防御")
			+ "。加成上限为" + green("+20") + "，对于生命值较高的角色，上限为" + green("45%阈值的三分之二") + "，两者取较高者（例如100生命值的冠军最高可达" + green("+29") + "）。\n\n"
			+ "生命值低于" + green("20%") + "时，你还会免疫" + green("新受伤") + "的效果，以及通常由受伤引起的" + green("士气损失") + "。"
		Icon = "ui/perks/BP_Augmenteds/perk_577.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_577_sw.png"
		verifyPrerequisites = function( _player, _tooltip )
		{
			// Hard-gate: must own Battle Forged. Pattern mirrors the
			// Body Fortress check, which uses perk.brawny.
			if (_player.getSkills().hasSkill("perk.battle_forged")) return true;
			_tooltip.push({
				id = 3,
				type = "hint",
				icon = "ui/icons/icon_locked.png",
				text = "需要特技：[color=" + ::Const.UI.Color.NegativeValue + "]锻造战甲[/color]"
			});
			return false;
		}
	});

	// -----------------------------------------------------------------------------------------
	// 2. Inject each perk into the desired Reforged PerkGroup at the desired tier.
	//    Format: "pg.rf_*" -> [ [tier_index_0_to_6, "perk.id"], ... ]
	//
	//    Timing note: by the time mod_reforged runs its AfterHooks bucket and calls
	//    ::DynamicPerks.PerkGroups.add for each of its groups, DPF's VeryLate bucket has
	//    already initialized PerkGroupIDs=[] on every perk in LookupMap - including ours,
	//    because we registered in Normal (which runs before VeryLate).
	// -----------------------------------------------------------------------------------------
	if (::mods_getRegisteredMod("mod_reforged"))
	{
		local groupToPerks = {
			"pg.rf_fast"        : [[3, "perk.bp_aug.quick"]]                   // tier 4 (stacks with Dynamic Duo, ~50/50 pick)
			"pg.rf_soldier"     : [[5, "perk.bp_aug.ahead_of_the_curve"]]      // tier 6
			"pg.rf_agile"       : [[6, "perk.bp_aug.poke_and_kite"]]           // tier 7 (stacks with Battle Flow, ~50/50 pick)
			"pg.rf_noble"       : [[6, "perk.bp_aug.doctrine_endurance"]]      // tier 7
			"pg.rf_bow"         : [[5, "perk.bp_aug.close_combat_archer"]]     // tier 6
			"pg.rf_knave"       : [[5, "perk.bp_aug.disguise_master"],       // tier 6 (one before The Shadow Reaper)
			                       [6, "perk.bp_aug.shadow_reaper"]]           // tier 7
			// v1.5.84: both perks back on tier 7 (row [6]). The earlier worry that
			// a shared row itself caused the bug was wrong — splitting them into
			// rows [3] and [6] in v1.5.83 did NOT fix it (bug still reproduced on
			// tier 4). The remaining hypothesis (user's) is that the bug came from
			// TWO gated perks in the SAME branch. That double-gate is now gone:
			// last_chance is gated on Battle Forged (Heavy Armor), body_fortress is
			// gated on Colossus (Tough branch). Two perks coexisting in one tier of
			// one branch is allowed by the tree structure.
			"pg.rf_heavy_armor" : [[6, "perk.bp_aug.body_fortress"],
			                       [6, "perk.bp_aug.last_chance"]]             // both tier 7; gates now in different branches
			"pg.rf_swift"       : [[3, "perk.bp_aug.tactician"]]               // tier 4 — alongside vanilla Offhand Training
		};

		local originalAdd = ::DynamicPerks.PerkGroups.add;
		::DynamicPerks.PerkGroups.add = function( _perkGroup )
		{
			if (_perkGroup.getID() in groupToPerks)
			{
				local tree = _perkGroup.m.Tree;
				foreach (pair in groupToPerks[_perkGroup.getID()])
				{
					tree[pair[0]].push(pair[1]);
				}
			}
			originalAdd(_perkGroup);
		}
	}

	// -----------------------------------------------------------------------------------------
	// 2b. Master of Disguise — hide a cloaked fighter from enemy AI by making him read as
	//     ALLIED to any foe outside his reveal range. Checked in BOTH directions, because
	//     the AI asks alliance from the viewer's side (enemy.isAlliedWith(cloakedBro)); a
	//     one-directional hook missed exactly that query. He stays in Faction.Player and
	//     remains fully player-controlled.
	//     CRASH-SAFETY: the engine also queries isAlliedWith mid-attack / death / retreat,
	//     when an actor can be dying, being removed, or travelling and its tile is stale —
	//     getDistanceTo against it there hard-crashes PAST try/catch (native). So we touch
	//     an actor's tile only after it passes the vanilla "stably placed" test (alive, on
	//     map, not dying, not moving/travelling — the exact gate actor.nut uses).
	// -----------------------------------------------------------------------------------------
	try
	{
		::mods_hookExactClass("entity/tactical/actor", function( cls )
		{
			local origIsAlliedWith = cls.isAlliedWith;
			cls.isAlliedWith = function( _other )
			{
				local allied = origIsAlliedWith.call(this, _other);
				try
				{
					if (allied) return true;	// already allied — nothing to hide
					if (_other == null || ::MSU.isNull(_other)) return allied;

					// Vanilla "safe to touch this actor's tile" test (see actor.nut). Reads
					// only flags/placement — never the tile — so it is safe on a dying or
					// mid-move actor. MUST pass before any getTile()/getDistanceTo below.
					local stablyPlaced = function( _a )
					{
						if (_a == null || ::MSU.isNull(_a)) return false;
						if (!_a.isAlive() || _a.isDying()) return false;
						if (!_a.isPlacedOnMap()) return false;
						if (_a.m.IsMoving) return false;
						if (::Tactical.getNavigator().isTravelling(_a)) return false;
						return true;
					};

					// True when _cloaked is camouflaged AND _viewer is beyond its reveal
					// range. Evaluated in both directions so it works whichever side the
					// AI asks alliance from.
					local hiddenFrom = function( _cloaked, _viewer )
					{
						if (!stablyPlaced(_cloaked) || !stablyPlaced(_viewer)) return false;
						local sk = _cloaked.getSkills();
						if (sk == null) return false;
						local cloak = sk.getSkillByID("effects.bp_aug.cloak");
						if (cloak == null) return false;	// not camouflaged
						return _cloaked.getTile().getDistanceTo(_viewer.getTile()) > cloak.getRevealRange();
					};

					// Never fool the actor whose turn it is. If the cloaked fighter is
					// the active entity, it is the one taking an action — aiming a ranged
					// or reach attack (Flaming Arrow, a shot past cover, a rapier lunge) —
					// so it must read real enemies as enemies. Otherwise its own
					// onVerifyTarget sees every target past its reveal range as an ally
					// and refuses it, leaving it able to hit only adjacent tiles. Enemies
					// are still fooled on THEIR turns, when the cloaked fighter isn't
					// active. isActiveEntity reads no tile, so it stays crash-safe here.
					local seq = ::Tactical.TurnSequenceBar;
					if (hiddenFrom(this, _other) && !seq.isActiveEntity(this)) return true;
					if (hiddenFrom(_other, this) && !seq.isActiveEntity(_other)) return true;

					return allied;
				}
				catch (runtimeErr)
				{
					return allied;	// never let a stealth check break targeting
				}
			}
		});
	}
	catch (installErr)
	{
		::logWarning("[BP Augmenteds] Master of Disguise isAlliedWith hook not installed: " + installErr);
	}

	// -----------------------------------------------------------------------------------------
	// 3. Close Combat Archer: allow quick_shot and aimed_shot while engaged in melee,
	//    but ONLY when the mainhand weapon is a Bow (not crossbow, not thrown, not sling).
	//
	//    We preserve every other check from the original isUsable() and only bypass the
	//    Zone-of-Control block.
	// -----------------------------------------------------------------------------------------
	local PerkID = "perk.bp_aug.close_combat_archer";

	local function shouldBypassZoC( _skill )
	{
		local container = _skill.getContainer();
		if (!container.hasSkill(PerkID)) return false;

		local actor = container.getActor();
		local weapon = actor.getMainhandItem();
		if (weapon == null) return false;

		return weapon.isWeaponType(::Const.Items.WeaponType.Bow);
	}

	::mods_hookExactClass("skills/actives/quick_shot", function(cls) {
		local original = cls.isUsable;
		cls.isUsable = function()
		{
			if (original.call(this)) return true;
			if (!shouldBypassZoC(this)) return false;
			if (!::Tactical.isActive()) return true;
			return this.skill.isUsable() && this.getAmmo() > 0;
		}
	});

	::mods_hookExactClass("skills/actives/aimed_shot", function(cls) {
		local original = cls.isUsable;
		cls.isUsable = function()
		{
			if (original.call(this)) return true;
			if (!shouldBypassZoC(this)) return false;
			if (!::Tactical.isActive()) return true;
			return this.skill.isUsable() && this.getAmmo() > 0;
		}
	});

	// Reforged's Flaming Arrow is an aimed_shot child class with its own ID, so
	// it needs the same bypass (otherwise a Close Combat Archer in melee range
	// could shoot normal arrows but never flaming ones).
	// It has no isUsable() of its own (inherited from aimed_shot): reading
	// cls.isUsable fails at hook time ("the index 'isUsable' does not exist"),
	// so the parent's version is called at run time through this.aimed_shot
	// (that one already carries the bypass above). Guarded in case Reforged is
	// missing / renames the skill.
	try {
		::mods_hookExactClass("skills/actives/rf_flaming_arrows_skill", function(cls) {
			cls.isUsable <- function()
			{
				if (this.aimed_shot.isUsable()) return true;
				if (!shouldBypassZoC(this)) return false;
				if (!::Tactical.isActive()) return true;
				return this.skill.isUsable() && this.getAmmo() > 0;
			}
		});
	} catch (e) {}

	// -----------------------------------------------------------------------------------------
	// Ghost Step movement-skill discount: while the actor has perk.bp_aug.ghost_step
	// AND is in the Monk Stance (light/no body armor with max condition <= 20,
	// light/no helmet with max condition <= 30, both hands empty),
	// Rotation and Footwork cost 0 Fatigue and 2 AP.
	// -----------------------------------------------------------------------------------------
	local function ghostStepActive( _skill )
	{
		local container = _skill.getContainer();
		if (container == null) return false;
		if (!container.hasSkill("perk.bp_aug.ghost_step")) return false;

		local actor = container.getActor();
		if (actor == null || actor.isNull()) return false;

		local items = actor.getItems();

		local body = items.getItemAtSlot(::Const.ItemSlot.Body);
		if (body != null && body.getConditionMax() > 20) return false;

		local head = items.getItemAtSlot(::Const.ItemSlot.Head);
		if (head != null && head.getConditionMax() > 30) return false;

		if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return false;
		if (items.getItemAtSlot(::Const.ItemSlot.Offhand)  != null) return false;

		return true;
	}

	foreach (skillPath in ["skills/actives/rotation", "skills/actives/footwork"])
	{
		::mods_hookExactClass(skillPath, function(cls) {
			// Base class skills/skill defines getFatigueCost() / getActionPointCost()
			// as thin wrappers over m.FatigueCost / m.ActionPointCost. Subclasses
			// footwork/rotation don't override them — these methods exist only
			// through inheritance, not as direct slots on this class table.
			//
			// In Squirrel, `cls.X = function() {...}` requires X to ALREADY exist
			// as a direct slot on cls (it's "assign existing"). Since these
			// methods are only inherited, that throws "the index does not exist".
			// We use the `<-` "new slot" operator to create direct slots, which
			// then shadow the inherited base methods at instance call time.
			//
			// We don't try to call an "original" — we just return m.FatigueCost /
			// m.ActionPointCost, which is what the base getter would have returned
			// (and is what Reforged's own create-hook mutates to retune costs).
			cls.getFatigueCost <- function()
			{
				return ghostStepActive(this) ? 0 : this.m.FatigueCost;
			}

			cls.getActionPointCost <- function()
			{
				return ghostStepActive(this) ? 2 : this.m.ActionPointCost;
			}
		});
	}

	// -----------------------------------------------------------------------------------------
	// rf_naked suppression for monks
	// -----------------------------------------------------------------------------------------
	// Monastery Training already cancels the Naked Resolve penalty
	// mathematically by multiplying BraveryMult back by 2.0 in onUpdate.
	// However the rf_naked status icon and its "50% less Resolve" tooltip
	// remain visible, which is misleading - the player sees the warning
	// while the actual penalty is gone.
	//
	// We hook rf_naked.isEnabled() so it returns false for actors with the
	// Monastery Training perk. rf_naked uses isEnabled() as the gate for
	// both isHidden() (icon visibility) and onUpdate() (penalty application),
	// so a single hook here removes both the icon AND the math in one go.
	// This means we also stop applying our +2.0 compensation - they cancel
	// each other out and we end at clean 1.0x BraveryMult.
	::mods_hookExactClass("skills/special/rf_naked", function(cls) {
		local original = cls.isEnabled;
		cls.isEnabled = function()
		{
			local container = this.getContainer();
			if (container != null && container.hasSkill("perk.bp_aug.monk_training"))
			{
				return false;
			}
			return original.call(this);
		}
	});

	// =====================================================================================
	// Hardened "Parry" perk — make it work for the unarmed monk too.
	// =====================================================================================
	// Without this hook, perk_hd_parry.isEnabled() returns false the
	// moment the monk drops to bare hands (it requires a 1H melee weapon
	// in mainhand). For a trained monk, the "weapon" IS his disciplined
	// body — parrying with the forearms is exactly what monastic
	// martial-arts training is about. We extend isEnabled() to accept
	// "actor has Monastery Training AND is in Monk Stance" as an
	// alternative qualifier. The rest of the perk's logic (RangedDefense
	// → MeleeDefense translation, ranged-loss-when-engaged, parry-on-
	// missed-attack visual & sound effects) needs no changes.
	//
	// One safeguard: the vanilla perk calls applyWeaponDamage() on the
	// mainhand item when a parry lands. For a monk that mainhand is null,
	// which would crash inside lowerCondition(). We hook onParry to skip
	// the weapon-damage call when there is no weapon (a fistful of air
	// can't get scratched). The visual sparkles and sfx still play.
	// =====================================================================================
	// Hardened "Parry" perk — make it work for the unarmed monk too.
	// =====================================================================================
	// Without this hook, perk_hd_parry.isEnabled() returns false the
	// moment the monk drops to bare hands (it requires a 1H melee weapon
	// in mainhand). For a trained monk, the "weapon" IS his disciplined
	// body — parrying with the forearms is exactly what monastic
	// martial-arts training is about. We extend isEnabled() to accept
	// "actor has Monastery Training AND is in Monk Stance" as an
	// alternative qualifier. The rest of the perk's logic (RangedDefense
	// → MeleeDefense translation, ranged-loss-when-engaged, parry-on-
	// missed-attack visual & sound effects) needs no changes.
	//
	// One safeguard: the vanilla perk calls applyWeaponDamage() on the
	// mainhand item when a parry lands. For a monk that mainhand is null,
	// which would crash inside lowerCondition(). We hook onParry to skip
	// the weapon-damage call when there is no weapon (a fistful of air
	// can't get scratched). The visual sparkles and sfx still play.
	//
	// Wrapped in try/catch so the mod runs cleanly when Hardened isn't
	// installed — mods_hookExactClass throws on unknown classes.
	try {
		::mods_hookExactClass("skills/perks/perk_hd_parry", function(cls) {
			local originalIsEnabled = cls.isEnabled;
			cls.isEnabled = function()
			{
				// Try the original check first — keeps full back-compat.
				if (originalIsEnabled.call(this)) return true;

				// Monk-Stance fallback: a Monastery-Training monk with no
				// shield, no mainhand weapon, not stunned/disarmed/fleeing.
				local actor = this.getContainer().getActor();
				if (actor.getMoraleState() == ::Const.MoraleState.Fleeing) return false;
				if (actor.getCurrentProperties().IsStunned) return false;
				if (actor.isArmedWithShield()) return false;
				if (!this.getContainer().hasSkill("perk.bp_aug.monk_training")) return false;

				// Use the same Monk-Stance gate the perk uses internally —
				// both hands empty, light armor, light helmet.
				local items = actor.getItems();
				if (items == null) return false;
				if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return false;
				if (items.getItemAtSlot(::Const.ItemSlot.Offhand)  != null) return false;
				local body = items.getItemAtSlot(::Const.ItemSlot.Body);
				if (body != null && body.getConditionMax() > 20) return false;
				local head = items.getItemAtSlot(::Const.ItemSlot.Head);
				if (head != null && head.getConditionMax() > 30) return false;

				return true;
			}

			// Same for isSkillParryable — vanilla requires the mainhand
			// to be a 1H melee weapon; for a monk we just need the
			// incoming attack to be a melee one.
			local originalIsSkillParryable = cls.isSkillParryable;
			cls.isSkillParryable = function( _skill )
			{
				// Re-use the original entirely when the actor has a
				// mainhand. That keeps modded weapons that customize
				// parryability behaving as Hardened intended.
				local actor = this.getContainer().getActor();
				if (actor.getMainhandItem() != null)
					return originalIsSkillParryable.call(this, _skill);

				// Unarmed-monk path: replicate just the "incoming melee
				// weapon attack" criterion, skipping the actor's-own-
				// weapon-required gate that the original starts with.
				if (!this.isEnabled()) return false;
				local item = _skill.getItem();
				return (!::MSU.isNull(item)
					&& item.isItemType(::Const.Items.ItemType.MeleeWeapon)
					&& _skill.isAttack());
			}

			// onParry: skip the weapon-damage call when the actor has no
			// weapon to damage. The sparkles + sound play unconditionally
			// so the visual feedback remains identical.
			local originalOnParry = cls.onParry;
			cls.onParry = function( _attacker )
			{
				local actor = this.getContainer().getActor();
				if (actor.getMainhandItem() == null)
				{
					// Manually replay just the visual + sfx half. We can't
					// chain to the original because it would dereference
					// a null weapon inside applyWeaponDamage.
					::Sound.play(::MSU.Array.rand(this.m.SoundOnParry),
						::Const.Sound.Volume.Skill, actor.getPos());
					foreach (particles in ::Const.Tactical.HD_ParrySparkles)
					{
						if ("init" in particles)
							particles.init(actor.getTile(), _attacker.getTile());
						::Tactical.spawnParticleEffect(false, particles.Brushes,
							actor.getTile(), particles.Delay, particles.Quantity,
							particles.LifeTimeQuantity, particles.SpawnRate,
							particles.Stages);
					}
					return;
				}
				originalOnParry.call(this, _attacker);
			}
		});
	} catch (e) {
		// Hardened not installed (or perk_hd_parry not registered yet) — silently skip.
		// The monk simply won't get parry benefits, which matches the
		// vanilla-Reforged play experience.
	}

	// -----------------------------------------------------------------------------------------
	// Camouflage x Hardened bag-item silhouettes.
	//
	// Hardened draws a faint silhouette of every Bag-slot item on the actor via
	// special.hd_bag_item_silhouettes (sprites "HD_BagSlotSprite_0".."_N"). Its
	// onUpdate runs with Order=VeryLast and re-shows + recolours those sprites on
	// every stat recalc, so once our cloak makes the figure translucent the
	// opaque bag silhouettes pile up on top and look bad — and hiding them from
	// the cloak effect would just flicker, because the manager redraws them after
	// us each recalc.
	//
	// Cleanest fix: make the manager's own isShowing() report false for a cloaked
	// actor. Its onUpdate already sets every bag sprite Visible=false at the top
	// and only re-enables them when isShowing() is true — so a cloaked bro keeps
	// all bag silhouettes hidden, and they reappear by themselves the instant the
	// cloak drops. No per-sprite bookkeeping, no flicker.
	//
	// Wrapped in try/catch: when Hardened (or this skill) isn't present,
	// mods_hookExactClass throws on the unknown class and we simply skip.
	// -----------------------------------------------------------------------------------------
	try {
		::mods_hookExactClass("skills/special/hd_bag_item_silhouettes", function(cls) {
			local originalIsShowing = cls.isShowing;
			cls.isShowing = function()
			{
				local c = this.getContainer();
				if (c != null && c.hasSkill("effects.bp_aug.cloak"))
					return false;	// camouflaged — hide the bag silhouettes
				return originalIsShowing.call(this);
			}
		});
	} catch (e) {
		// Hardened not installed (or hd_bag_item_silhouettes not registered) — skip.
	}

	// =====================================================================================
	// 4. Two-Weapon Fighter perk
	//    - registers a new perk + a new PerkGroup `pg.bp_aug.two_weapon` (background-locked)
	//    - hooks item_container.equip to allow 1H melee weapons into the offhand slot
	//    - hooks actor.onAnySkillExecutedFully for the 15% / 100% follow-up attack
	// =====================================================================================
	registerPerk({
		ID = "perk.bp_aug.two_weapon_fighter"
		Script = "scripts/skills/perks/perk_bp_aug_two_weapon_fighter"
		Name = "双武器斗士"
		Tooltip = "让双手同样擅长战斗。主手已装备武器且副手空闲时，可在背包或物资箱中右键点击单手近战武器，将其装备到副手，其技能可与主手武器一同使用。"
			+ "\n\n双持两把近战武器时，每次近战攻击伤害" + green("+20%") + "（双手均适用）。"
			+ "\n\n用" + green("任意一只手") + "的武器进行基础攻击后，有" + green("20%") + "概率用" + green("另一只手") + "的武器追加一次基础攻击（右手攻击则左手追击，左手攻击则右手追击，与武器在哪只手无关）。消耗疲劳，不消耗行动点。"
			+ "\n\n" + green("注意：") + "双持时“双手握持”的加成不会生效，其加成由上述+20%伤害取代。"
			+ "\n\n副手不能装备盾牌、网、旗帜或手榴弹等非武器物品；远程主手武器不适用。追击仅由基础攻击触发，不会由斩首、还击等特殊技能触发。"
			+ "\n\n" + green("特质联动：")
			+ "\n - " + green("巨人") + "角色力气极大，双手武器在他手中视同单手：他可以在" + "每只手" + "各持一把双手近战武器（例如巨剑+战锤）。只要任意一只手持有双手武器，" + red("+20%") + "双持伤害便不再生效（双手武器的组合本身已经足够强大）。"
			+ "\n - " + green("矮小") + "角色身形过小，无法使用双手" + green("近战") + "武器（巨剑、长柄战锤、重型锤等），无论主手还是副手，即使拥有该特技也不行。双手" + green("远程") + "武器（弓、弩、重型投掷武器）则不受限制：拉弓或架弩并不需要魁梧的身躯。"
		Icon = "ui/perks/BP_Augmenteds/perk_566.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_566_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.florentine_stance"
		Script = "scripts/skills/perks/perk_bp_aug_florentine_stance"
		Name = "佛罗伦萨双刃架势"
		Tooltip = "精通双刃格斗。处于“双武器架势”时，额外获得相当于当前决心12%的近战防御（最高+15），并使副手追击概率提高5%（从20%提高至25%）。"
		Icon = "ui/perks/BP_Augmenteds/perk_567.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_567_sw.png"
	});

	registerPerk({
		ID = "perk.hr.woe_of_iron"
		Script = "scripts/skills/perks/perk_hr_woe_of_iron"
		Name = "铁之苦难"
		Tooltip = "铁甲不是盾牌，而是靶子。每次近战命中都会造成额外护甲伤害，数值相当于目标当前护甲耐久的8%（护甲越厚、损坏越少，额外伤害越高）。对无护甲目标无效。"
		Icon = "ui/perks/BP_Augmenteds/perk_568.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_568_sw.png"
	});

	// =====================================================================================
	// 5. Martial Arts Master branch (pg.bp_aug.martial_arts_master)
	//    Tier 3: perk.bp_aug.monk_training - gate, no lock
	//    Tier 5: perk.bp_aug.ghost_step    - locked behind monk_training
	//    Tier 6: perk.bp_aug.spiritual_armor - locked behind monk_training
	//    Tier 7: perk.bp_aug.qi_energy     - locked behind monk_training, also grants
	//                                         active skill Laying on Hands
	//
	//    Locks are enforced via verifyPrerequisites - returns false (and pushes
	//    a tooltip line) when the actor doesn't already have monk_training.
	//    Pattern lifted from Reforged perk_defs.nut (Swordmaster mutual locks).
	// =====================================================================================

	// Helper closure to avoid copy-pasting the same prerequisite check three times.
	local function makeRequiresPerk( _requiredPerkID, _humanName )
	{
		return function( _player, _tooltip ) {
			foreach (s in _player.getSkills().m.Skills)
			{
				if (!s.isGarbage() && s.getID() == _requiredPerkID) return true;
			}
			_tooltip.push({
				id = 3,
				type = "hint",
				icon = "ui/icons/icon_locked.png",
				text = "已锁定：需要先解锁特技“" + _humanName + "”"
			});
			return false;
		};
	}

	registerPerk({
		ID = "perk.bp_aug.monk_training"
		Script = "scripts/skills/perks/perk_bp_aug_monk_training"
		Name = "修道院训练"
		Tooltip = "\"我的肉身是圣殿，双拳便是支柱。\"\n\n"
			+ "多年抄写布满尘埃的典籍，让你的指节变得坚硬；无数小时的静默冥想，则教会你将精神力量凝聚于指尖。僧侣为何要挥舞会生锈的钢铁，或会腐朽的木头？你终于明白，人类真正需要的唯一武器就是自己的身体——这是上天赐予的完美器具。\n\n"
			+ "如今，当你将誓言的全部力量灌注于一拳，砸向趾高气扬的佣兵下巴，或是轰进兽人蛮子的肋骨时，那清脆的声响比任何教堂钟声都更悦耳。\n\n"
			+ "处于" + green("僧侣架势") + "时（身体护甲不高于" + green("20")
			+ "，头盔不高于" + green("30") + "，且" + green("双手均未装备武器") + "）：\n"
			+ " - 获得剩余体力" + green("7%") + "的近战防御加成；疲劳越高，加成越低。\n"
			+ " - 获得当前主动值" + green("6%") + "的远程防御加成。\n"
			+ " - 每次基础徒手攻击有" + green("45%") + "概率追加一次徒手攻击；拥有“气之能量”时提高至" + green("70%") + "。追加攻击的命中率降低"
			+ ::Const.UI.getColorized("-5%", ::Const.UI.Color.NegativeValue) + "。\n"
			+ " - 每次徒手追加攻击有" + green("15%") + "概率使目标眩晕。\n"
			+ " - 处于僧侣架势时，触及距离固定为基础值" + green("1") + "（不受体型微小的-1、体型巨大的+1及其他修正影响，最低始终为1）。\n"
			+ " - 每次徒手攻击命中（普通攻击或追加攻击均可），都会在基础值上额外获得" + green("+1触及距离") + "，最多叠加至"
			+ green("+5") + "（有效触及距离最高为6）。攻击未命中会清空加成。层数会保留到敌方回合结束，并在你下回合开始时或战斗结束时重置。\n\n"
			+ "此外，立下僧侣誓言后，你在未穿戴护甲战斗时不会受到" + green("赤身惩罚") + "：对受过训练的僧侣而言，裸露的肉身代表修行，而非弱点。"
		Icon = "ui/perks/BP_Augmenteds/perk_569.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_569_sw.png"
	});

	registerPerk({
		ID = "perk.bp_aug.ghost_step"
		Script = "scripts/skills/perks/perk_bp_aug_ghost_step"
		Name = "幽灵步"
		Tooltip = "\"世间万物皆为幻象，战斗不过是影子的舞蹈。\" "
			+ "你的师父生前常把这句话挂在嘴边——直到某一天，他从上锁的牢房中永远消失。\n\n"
			+ "掌握幽灵步后，你如葬火升起的烟雾般穿行战场。敌人狂怒挥刀，砍中的却只有空气。当重甲骑士在泥泞中挣扎、在头盔里喘不过气时，你只需轻吸一口气，迈出一步，便毫不费力地出现在他的身后。\n\n"
			+ "处于" + green("僧侣架势") + "时：\n"
			+ " - " + green("转向") + "和" + green("步法") + "消耗" + green("0点疲劳") + "与" + green("2行动点") + "。\n"
			+ " - 获得当前主动值" + green("5%") + "的近战防御和远程防御加成。"
		Icon = "ui/perks/BP_Augmenteds/perk_570.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_570_sw.png"
		verifyPrerequisites = makeRequiresPerk("perk.bp_aug.monk_training", "修道院训练")
	});

	registerPerk({
		ID = "perk.bp_aug.spiritual_armor"
		Script = "scripts/skills/perks/perk_bp_aug_spiritual_armor"
		Name = "灵性护甲"
		Tooltip = "\"坚定的精神，才是更好的盾牌。\"\n\n"
			+ "肉身不过是灵魂暂居的容器，但经年累月的苦修让它变得出奇坚韧。数十年的禁食与严苛苦行并非徒劳。年迈、半盲的院长曾因你在圣诗中犯下最细微的错误而鞭笞你多年；如今，敌人的匕首刺来，也不过像友人轻拍肩膀。你学会了让心智脱离受苦的肉体。刀刃划破皮肤时，你只会想起修道院没有暖炉的寒冬，然后明白：自己经历过更糟的事。\n\n"
			+ "周遭世界充满虚妄、垂死者的哀嚎与污秽身体的恶臭；而你的内心只有废弃牢房的寂静，以及晨祷的回声。当同伴看到血流成河的战场而惊慌失措时，你只是温顺地叹息，记得世间万物终将消逝。\n\n"
			+ "不死生物的凄厉尖叫、古老墓地里的幽魂、兽人的咆哮——没有任何事物能扰乱你的平静。你看着飞向自己头颅的战斧，神情淡然，就像整夜守夜时看待嗡嗡飞过的苍蝇。\n\n"
			+ "处于" + green("僧侣架势") + "时，每点当前决心可使受到的生命伤害降低" + green("0.4%")
			+ "，最高降低" + green("60%") + "（决心达到150时封顶）。此效果不会减少护甲伤害——守护你的是精神，而非衣甲。"
		Icon = "ui/perks/BP_Augmenteds/perk_571.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_571_sw.png"
		verifyPrerequisites = makeRequiresPerk("perk.bp_aug.monk_training", "修道院训练")
	});

	registerPerk({
		ID = "perk.bp_aug.qi_energy"
		Script = "scripts/skills/perks/perk_bp_aug_qi_energy"
		Name = "气之能量"
		Tooltip = "你已领悟万物体内流动的能量奥秘。你的攻击不再只是血肉与血肉的碰撞——"
			+ "每一次动作都在释放你积蓄的精神之力，这股力量能径直穿透任何护甲。\n\n"
			+ "但这股力量如同风中的烛火：身体精力充沛时燃得最旺。越疲惫，你体内的火花就越黯淡。"
			+ "想要一击毙命，就必须保持冷静、体力充沛。愤怒与粗重的喘息，在战斗中可不是好伙伴。\n\n"
			+ "处于" + green("僧侣架势") + "时，每次近战命中都会额外造成" + green("无视护甲的生命伤害")
			+ "，数值为剩余体力的随机" + green("14–18%") + "（每次命中单独计算），最高" + green("+30点生命") + "。疲劳越高，加成越弱——"
			+ "气只会在平静而充沛的身体里自由流动。\n\n"
			+ "同时将“修道院训练”提供的徒手追击概率从45%提高至" + green("70%") + "。\n\n"
			+ "基础徒手攻击后，有" + green("10%") + "概率立即对" + green("随机相邻敌人") + "（原目标除外）追加第三次攻击。该追加攻击消耗疲劳但不消耗行动点，且命中率"
			+ ::Const.UI.getColorized("-10%", ::Const.UI.Color.NegativeValue) + "。\n\n"
			+ "每次徒手攻击（包括追击）额外消耗" + green("+3") + "点疲劳。\n\n"
			+ "同时获得主动技能" + green("覆手疗愈") + "（每回合一次），可治疗盟友并解除中毒、流血和魅惑效果。"
		Icon = "ui/perks/BP_Augmenteds/perk_572.png"
		IconDisabled = "ui/perks/BP_Augmenteds/perk_572_sw.png"
		verifyPrerequisites = makeRequiresPerk("perk.bp_aug.monk_training", "修道院训练")
	});

	// Mark the perk's PerkGroupIDs so DPF doesn't crash later when adding the group.
	// DPF's VeryLate bucket initializes PerkGroupIDs=[] on every perk in LookupMap
	// that exists at that moment. Our perk is registered in the Normal bucket, so DPF
	// will see it. But just in case the registration order shifts, we set it ourselves.
	foreach (id in [
		"perk.bp_aug.two_weapon_fighter",
		"perk.bp_aug.florentine_stance",
		"perk.hr.woe_of_iron",
		"perk.bp_aug.monk_training",
		"perk.bp_aug.ghost_step",
		"perk.bp_aug.spiritual_armor",
		"perk.bp_aug.qi_energy"
	])
	{
		local def = ::Const.Perks.findById(id);
		if (def != null && !("PerkGroupIDs" in def))
		{
			def.PerkGroupIDs <- [];
		}
	}

	// Helper: can this weapon currently sit in the offhand slot?
	// v1.5.27: accept 2H melee for Huge actors.
	local function isOffhandableWeapon( _item, _actor = null )
	{
		if (_item == null) return false;
		if (!::MSU.isKindOf(_item, "weapon")) return false;
		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
		// Throwing weapons are flagged as RangedWeapon - exclude them.
		if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;

		local huge = _actor != null && !::MSU.isNull(_actor)
			&& _actor.getSkills() != null
			&& _actor.getSkills().hasSkill("trait.huge");

		if (_item.isItemType(::Const.Items.ItemType.TwoHanded))
		{
			return huge;
		}
		if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
		// 1H melee: 2H weapons also declare BlockedSlotType = Offhand (belt-and-suspenders).
		if (_item.getBlockedSlotType() == ::Const.ItemSlot.Offhand) return false;
		return true;
	}

	// -------------------------------------------------------------------------------
	// 4a. Allow valid 1H melee weapons into the offhand slot.
	//
	//     Architecture (rewritten in 1.5.11 — pure Legends-style, no SlotType mutation):
	//
	//     Why the rewrite?
	//       * 1.4.9 mutated item.m.SlotType permanently to Offhand. Engine paths
	//         worked natively (no ghost), but town/settlement entry triggers an
	//         autosave with an item-restoration pass that doesn't go through
	//         our cls.unequip — which leaks an item with m.SlotType=Offhand into
	//         transient state, and on the next save/load the sword can be lost.
	//       * 1.5.8 hybrid (mutate + onDeserialize fallback) hid the symptom but
	//         the underlying state-mismatch still surfaced when the player's
	//         party entered a settlement.
	//       * Legends has the same offhand-1H-melee feature working for years
	//         without any of these issues. Inspecting their code shows the
	//         answer: never mutate m.SlotType. Identify the item by its
	//         CURRENT slot (getCurrentSlotType()=Offhand) instead.
	//         The visual "ghost on unequip" symptom that scared us off this
	//         approach in 1.5.2 is solved by overriding weapon.onEquip /
	//         onUnequip to update the appearance based on the CURRENT slot,
	//         not on m.SlotType.
	//
	//     Identifying "perk-offhanded" weapons:
	//       item.getSlotType()        == Mainhand   (its declared/class slot)
	//       item.getCurrentSlotType() == Offhand    (where it's actually placed)
	//       AND it's a 1H melee weapon (not throwing/2H — the offhand placement
	//       only ever holds those by our perk's hand)
	//
	//     Vanilla never produces this combination on its own — real offhand
	//     items (shields, throwing nets, banners, grenades) declare
	//     m.SlotType=Offhand at class level, so getSlotType()==Mainhand
	//     uniquely identifies our placement.
	//
	//     Save/load: nothing custom in the stream. Vanilla onSerialize writes
	//     the slot-key from m.Items as-is (Offhand for our sword), and on load
	//     our onDeserialize override sees "slotType=Offhand + item.getSlotType()
	//     ==Mainhand" and places the sword directly into m.Items[Offhand][0],
	//     bypassing vanilla equip() validation. Old 1.4.x and 1.5.8+ saves
	//     both load: in 1.5.8+ saves the item has m.SlotType=Offhand, which
	//     we revert on load (see "SANITY MIGRATION" below) so subsequent
	//     handling can use the new identification scheme.
	// -------------------------------------------------------------------------------
	local TwoWeaponPerkID = "perk.bp_aug.two_weapon_fighter";

	// True if `_item` is a 1H melee weapon currently sitting in the offhand
	// slot — i.e. our perk's placement.
	local function isPerkOffhanded( _item )
	{
		if (_item == null) return false;
		if (_item.getCurrentSlotType() != ::Const.ItemSlot.Offhand) return false;
		// BUG2 FIX: masked 2H offhand (Huge dual-wield). maskOffhand2H forced
		// m.SlotType=Offhand and cleared the One/TwoHanded bits, so the 1H-style
		// identification below misses it. The sentinel uniquely marks our 2H
		// placement, so accept it here.
		if (("bp_aug_huge_offhand_2h" in _item.m) && _item.m.bp_aug_huge_offhand_2h)
			return true;
		if (_item.getSlotType() != ::Const.ItemSlot.Mainhand) return false;
		if (!::MSU.isKindOf(_item, "weapon")) return false;
		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
		if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;
		return true;
	}

	// =====================================================================================
	// FIX: Reforged "Offhand Training" must NOT zero the AP cost of a melee
	// weapon we placed in the offhand via Two-Weapon Fighter.
	// =====================================================================================
	// perk_rf_offhand_training.onAfterUpdate() grants a free first-use-per-turn
	// by iterating the OFFHAND item's skills and setting their m.ActionPointCost
	// to 0 (intended for light offhand *items*: bucklers, tools, throwing nets).
	//
	// Two-Weapon Fighter repurposes the offhand slot to hold a real 1H/2H melee
	// weapon. Since a dagger's StaminaModifier (0) clears the perk's
	// StaminaModifierThreshold (-10), Offhand Training happily zeroes the dagger's
	// basic Stab AP cost — so on the tactical map the dagger attack shows 0 AP
	// instead of its real cost. This is the "0 AP dagger attack" bug.
	//
	// Fix: when the offhand currently holds one of OUR perk-offhanded melee
	// weapons, skip Offhand Training's discount entirely. A perk-offhanded melee
	// weapon and a light offhand item can never occupy the offhand at the same
	// time, so this never removes a free use the player should have kept.
	//
	// Wrapped in try/catch so Augmenteds still loads if Reforged is absent or
	// renames the class (mods_hookExactClass throws on unknown classes).
	try {
		::mods_hookExactClass("skills/perks/perk_rf_offhand_training", function(cls) {
			local originalOnAfterUpdate = cls.onAfterUpdate;
			cls.onAfterUpdate = function( _properties )
			{
				local actor = this.getContainer().getActor();
				if (actor != null && !::MSU.isNull(actor))
				{
					local offhand = actor.getOffhandItem();
					if (offhand != null && isPerkOffhanded(offhand))
						return;   // our melee offhand weapon — no free-AP discount
				}
				originalOnAfterUpdate.call(this, _properties);
			}
		});
	} catch (error) {}

	// True if `_item` is *eligible* for the offhand placement.
	// Used by tryDualWieldEquip and the perk's own checks.
	//
	// v1.5.27: a Huge bro may also place a TWO-HANDED melee weapon in his
	// offhand. Pass the actor to enable that branch — the existing 1H case
	// always works regardless of the actor argument.
	local function isOffhandableMelee( _item, _actor = null )
	{
		if (_item == null) return false;
		if (_item.getSlotType() != ::Const.ItemSlot.Mainhand) return false;
		if (!::MSU.isKindOf(_item, "weapon")) return false;
		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
		if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;

		local huge = _actor != null && !::MSU.isNull(_actor)
			&& _actor.getSkills() != null
			&& _actor.getSkills().hasSkill("trait.huge");

		if (_item.isItemType(::Const.Items.ItemType.TwoHanded))
		{
			// 2H weapons block the offhand by design; only allowed for Huge bros.
			return huge;
		}
		// 1H melee: unchanged from <=1.5.26 behaviour.
		if (_item.getBlockedSlotType() != null) return false;
		if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
		return true;
	}

	// Predicate used in onDeserialize to detect a 1H melee weapon by its
	// type flags alone (slot-independent). Same as isOffhandableMelee but
	// without the m.SlotType==Mainhand check, since legacy 1.5.8+ saves
	// have m.SlotType=Offhand on these items and need to be migrated.
	local function isOneHandedMeleeWeaponClass( _item )
	{
		if (_item == null) return false;
		if (_item.getBlockedSlotType() != null) return false;
		if (!::MSU.isKindOf(_item, "weapon")) return false;
		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
		if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;
		return true;
	}

	// ===================================================================
	// 2H masquerade helpers — Huge dual-wield support.
	//
	// The BB JS character-screen rejects any state where a TwoHanded item
	// has a peer item in the offhand slot. To keep dual-wield 2H+2H
	// (and 2H mh + 1H oh) viable on Huge bros, we temporarily strip the
	// engine flags that trigger this rejection. Item identity is preserved
	// via the bp_aug_huge_* sentinels so we can restore canonical state
	// when the item leaves the slot.
	//
	// Offhand 2H mask (all three fields):
	//   m.SlotType        Mainhand -> Offhand
	//   m.BlockedSlotType Offhand  -> null
	//   m.ItemType        clears the TwoHanded bit
	//
	// Mainhand 2H mask (only fired when offhand is occupied):
	//   m.BlockedSlotType Offhand  -> null
	//   m.ItemType        clears the TwoHanded bit
	//
	// Combat impact of clearing TwoHanded:
	//   * Heavy Weapons perk doesn't apply to masked items
	//   * Two-Weapon Fighter perk DOES apply (the items "look" 1H)
	//   * Damage / AP / animation read from m.RegularDamage /
	//     m.WeaponBaseDamage / per-skill m.ActionPointCost — unaffected
	// ===================================================================
	local function maskOffhand2H( _item )
	{
		_item.m.SlotType = ::Const.ItemSlot.Offhand;
		_item.m.BlockedSlotType = null;
		_item.m.ItemType = _item.m.ItemType & (~::Const.Items.ItemType.TwoHanded);
		if (!("bp_aug_huge_offhand_2h" in _item.m))
			_item.m.bp_aug_huge_offhand_2h <- true;
		else
			_item.m.bp_aug_huge_offhand_2h = true;
	}
	local function unmaskOffhand2H( _item )
	{
		_item.m.SlotType = ::Const.ItemSlot.Mainhand;
		_item.m.BlockedSlotType = ::Const.ItemSlot.Offhand;
		_item.m.ItemType = _item.m.ItemType | ::Const.Items.ItemType.TwoHanded;
		_item.m.bp_aug_huge_offhand_2h = false;
	}
	local function maskMainhand2H( _item, _container )
	{
		_item.m.BlockedSlotType = null;
		_item.m.ItemType = _item.m.ItemType & (~::Const.Items.ItemType.TwoHanded);
		if (!("bp_aug_huge_mh_mask" in _item.m))
			_item.m.bp_aug_huge_mh_mask <- true;
		else
			_item.m.bp_aug_huge_mh_mask = true;

		// Critical: vanilla 2H equip leaves a -1 ghost marker in
		// m.Items[Offhand][0]. The character-screen UI reads this marker
		// to render the offhand as "blocked by 2H" — invisible to clicks,
		// invisible to anything we'd want to put there. Clear it now so
		// the offhand reads as truly empty and our placement can land.
		if (_container != null)
		{
			local ohArr = _container.m.Items[::Const.ItemSlot.Offhand];
			for (local i = 0; i < ohArr.len(); i++)
			{
				if (ohArr[i] == -1) ohArr[i] = null;
			}
		}
	}
	local function unmaskMainhand2H( _item, _container )
	{
		_item.m.BlockedSlotType = ::Const.ItemSlot.Offhand;
		_item.m.ItemType = _item.m.ItemType | ::Const.Items.ItemType.TwoHanded;
		_item.m.bp_aug_huge_mh_mask = false;

		// Restore the -1 ghost marker now that we're back to canonical
		// single-2H state. Vanilla render code expects it; without it the
		// offhand slot looks "open" even though equipping anything would
		// fail vanilla's BlockedSlotType check.
		if (_container != null)
		{
			local ohArr = _container.m.Items[::Const.ItemSlot.Offhand];
			if (ohArr.len() > 0 && ohArr[0] == null)
			{
				ohArr[0] = -1;
			}
		}
	}

	// Count free bag slots — only the UnlockedBagSlots prefix is usable
	// per vanilla addToBag semantics. Used by the cls.unequip cascade
	// to bail out when there's not enough room for the offhand item
	// plus the mainhand item that vanilla will try to bag after us.
	local function countBagFreeSlots( _container )
	{
		if (_container == null) return 0;
		if (!("Items" in _container.m)) return 0;
		local arr = _container.m.Items[::Const.ItemSlot.Bag];
		if (arr == null) return 0;
		local limit = _container.m.UnlockedBagSlots;
		if (limit > arr.len()) limit = arr.len();
		local free = 0;
		for (local i = 0; i < limit; i++)
		{
			if (arr[i] == null) free = free + 1;
		}
		return free;
	}

	// Hook items/item_container — pure Legends-style.
	::mods_hookExactClass("items/item_container", function(cls) {

		// equip() — when a 1H melee mainhand-class weapon is equipped while
		// mainhand is full and offhand is free, place it directly into
		// m.Items[Offhand][0] bypassing vanilla equip()'s slot-type
		// validation. Mirrors Legends' approach exactly.
		//
		// v1.5.27 additions:
		//   * TINY actors: refuse to equip any 2H weapon (mainhand or offhand).
		//   * HUGE actors: 2H weapons may be placed in mainhand WITHOUT marking
		//     the offhand slot as blocked, and a SECOND 2H weapon may be
		//     placed directly into the offhand if Two-Weapon Fighter is owned.
		local origEquip = cls.equip;
		cls.equip = function( _item )
		{
			if (_item == null) return false;

			local actor = this.m.Actor;
			local actorOK = actor != null && !::MSU.isNull(actor) && actor.getSkills() != null;
			local tiny = actorOK && actor.getSkills().hasSkill("trait.tiny");
			local huge = actorOK && actor.getSkills().hasSkill("trait.huge");
			local isWeapon = _item.isItemType(::Const.Items.ItemType.Weapon);
			local isTwoHanded = isWeapon && _item.isItemType(::Const.Items.ItemType.TwoHanded);

			local isRanged    = isWeapon && _item.isItemType(::Const.Items.ItemType.RangedWeapon);

			// ---------------- TINY: refuse 2H MELEE weapons --------------
			// Bows, crossbows and other 2H ranged weapons remain allowed —
			// a small frame can pull a string just fine, what's prohibitive
			// is two-handed *melee* (great swords, polehammers, mauls, etc.).
			// Throwing weapons that are also flagged TwoHanded (e.g. boulder)
			// pass through as well, since RangedWeapon overrides the block.
			if (tiny && isTwoHanded && !isRanged)
			{
				return false;
			}

			// ---------------- HUGE: 2H melee handling --------------------
			// Huge bros bypass the BlockedSlotType check entirely. A 2H going
			// into the mainhand never marks the offhand as -1, and a second
			// 2H may go into the offhand if the perk is owned and the slot
			// is free.
			//
			// v1.5.64: diagnostic build. Every meaningful condition + path
			// logs to log.html so we can pinpoint what the UI is actually
			// calling. Strip this once the duplicate-on-right-click case
			// is solved.
			if (huge && isTwoHanded
				&& _item.isItemType(::Const.Items.ItemType.MeleeWeapon)
				&& !_item.isItemType(::Const.Items.ItemType.RangedWeapon)
				&& _item.getSlotType() == ::Const.ItemSlot.Mainhand)
			{
				local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
				local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
				local hasPerk = actor.getSkills().hasSkill(TwoWeaponPerkID);

				// Migrate any legacy -1 marker the offhand may carry from a
				// pre-1.5.27 save where this Huge bro had a 2H in mainhand
				// under vanilla rules. A leftover -1 would otherwise block
				// further placements forever.
				if (oh == -1)
				{
					this.m.Items[::Const.ItemSlot.Offhand][0] = null;
					oh = null;
				}

				local target;
				if (mh == null)
				{
					// Place into mainhand without setting the -1 blocked marker.
					target = ::Const.ItemSlot.Mainhand;
				}
				else if (oh == null
					&& hasPerk
					&& !mh.isItemType(::Const.Items.ItemType.RangedWeapon))
				{
					// Mainhand occupied → perk-offhand placement.
					target = ::Const.ItemSlot.Offhand;
				}
				else
				{
					return false;
				}

				// Clean up wherever the item currently lives. We can't rely
				// on unequip()/removeFromBag() because:
				//   * unequip() bails if CurrentSlotType is None or Bag
				//   * removeFromBag() bails if CurrentSlotType isn't Bag
				// Walk the source container manually instead.
				local src = _item.getContainer();

				if (src != null)
				{
					// Scan every slot type on the source container.
					foreach (slotType, slotArr in src.m.Items)
					{
						for (local i = 0; i < slotArr.len(); i++)
						{
							if (slotArr[i] == _item)
							{
								slotArr[i] = null;
							}
						}
					}

					// Clear any -1 marker the item left in its blocked
					// slot on the source container (for vanilla 2H placed
					// into mainhand, this marker lives in offhand).
					if (_item.getBlockedSlotType() != null)
					{
						local bsl = src.m.Items[_item.getBlockedSlotType()];
						for (local i = 0; i < bsl.len(); i++)
						{
							if (bsl[i] == -1) { bsl[i] = null; break; }
						}
					}
					// Fire onUnequip / onRemovedFromBag so anything that
					// the item attached to the source (sprites, listeners)
					// gets cleaned. Wrap in try/catch — some items don't
					// implement these and we don't want a crash.
					local prevSlot = _item.getCurrentSlotType();
					try {
						if (prevSlot == ::Const.ItemSlot.Bag)
							_item.onRemovedFromBag();
						else if (prevSlot != ::Const.ItemSlot.None)
							_item.onUnequip();
					} catch (e) {}
				}

				// Defensive sweep: the engine's UI rollback path can leave
				// a stale reference to _item in the world (party) stash,
				// which manifests as a visible duplicate in the inventory
				// pane after the bro picks up its equip-side. Catch and
				// scrub. Wrapped because ::World.Assets may not be
				// populated in every call context (e.g. on world init).
				try {
					if ("World" in ::getroottable()
						&& "Assets" in ::World
						&& !::MSU.isNull(::World.Assets))
					{
						local stash = ::World.Assets.getStash();
						if (stash != null && "m" in stash && "Items" in stash.m)
						{
							foreach (slotArr in stash.m.Items)
							{
								if (slotArr == null) continue;
								for (local i = 0; i < slotArr.len(); i++)
								{
									if (slotArr[i] == _item)
									{
										slotArr[i] = null;
									}
								}
							}
						}
					}
				} catch (e) {}
				_item.setContainer(null);
				_item.setCurrentSlotType(::Const.ItemSlot.None);

				// Now place into target slot.
				this.m.Items[target][0] = _item;
				_item.setContainer(this);
				_item.setCurrentSlotType(target);

				// SlotType + BlockedSlotType + ItemType masquerade. The JS
				// character-screen validator at
				// character_screen_datasource.js:909 fires "Invalid data
				// result" if it finds an item whose ItemType has the
				// TwoHanded bit but is sitting in the offhand slot. It
				// also renders the offhand slot as a "ghost" (the -1
				// blocked-slot visual) whenever the MAINHAND item has
				// BlockedSlotType=Offhand — which every vanilla 2H does.
				// v1.5.64 cleared SlotType and BlockedSlotType alone —
				// that wasn't enough; the validator still rolled back the
				// equip AND the inventory still rendered a ghost.
				//
				// v1.5.65: full masquerade for the offhand 2H plus a
				// separate mask on the mainhand 2H to suppress the ghost
				// render. Sentinels stored on m so the unequip hooks can
				// restore canonical state when each item leaves the slot.
				// Combat behavior is preserved because damage/AP/animation
				// read from m.RegularDamage / m.WeaponBaseDamage /
				// m.WeaponType (none of which are touched). Only perks
				// gated explicitly on isItemType(TwoHanded) — Heavy
				// Weapons being the notable one — won't apply to the
				// offhanded 2H. That's acceptable: a Huge bro using a 2H
				// as a side weapon shouldn't get the same bonus as
				// wielding it properly.
				if (target == ::Const.ItemSlot.Mainhand
					&& _item.isItemType(::Const.Items.ItemType.TwoHanded))
				{
					// Mainhand 2H going in fresh. If offhand is already
					// occupied (rare — usually offhand items get placed
					// after the mh), apply the full mask now. Otherwise
					// leave canonical state until the user equips
					// something to offhand and we mask then. This way a
					// Huge bro using a single 2H still gets Heavy Weapons
					// and other TwoHanded-gated perks.
					local existingOh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
					if (existingOh != null && existingOh != -1)
					{
						maskMainhand2H(_item, this);
					}
					else if (_item.m.BlockedSlotType != null)
					{
						// Canonical single-2H state. Vanilla equip would
						// have stamped a -1 ghost into the cell pointed
						// to by m.BlockedSlotType (always Offhand for
						// vanilla 2H). Our direct-placement code above
						// bypassed that step. Add it now — several vanilla
						// code paths assume the ghost is present whenever
						// the mainhand has BlockedSlotType set. Notably:
						// the dropPaperdollItemIntoBag callback at
						// character_screen_datasource.js:1313 bails with
						// "Invalid data result" when the C++ binding's
						// state serializer hits the inconsistency
						// (TwoHanded item in mh, null where -1 expected
						// in offhand). User-reported in v1.5.71.
						local bs = _item.m.BlockedSlotType;
						if (bs >= 0 && bs < this.m.Items.len())
						{
							local bsArr = this.m.Items[bs];
							if (bsArr.len() > 0 && bsArr[0] == null)
							{
								bsArr[0] = -1;
							}
						}
					}
				}
				else if (target == ::Const.ItemSlot.Offhand
					&& _item.isItemType(::Const.Items.ItemType.TwoHanded))
				{
					// BUG1 ROOT FIX (v1.5.78): call onEquip() BEFORE masking.
					// Weapon attack skills are registered in the weapon's own
					// m.Skills and copied into the actor's skill container by
					// item.onEquip(). If we mask first (clearing the TwoHanded
					// bit and forcing m.SlotType=Offhand) and THEN call onEquip,
					// the engine binds the attacks to an inconsistent item state
					// — the skill dump showed getItem() != offhand and
					// offhand.getSkills() intermittently collapsing to len=0,
					// so skills.update() kept evicting the offhand attacks (the
					// "sometimes shows, sometimes doesn't" bug). Equipping while
					// the item is still a clean 2H binds the attacks to the
					// correct instance; the mask then applies on top and the
					// attacks persist.
					_item.onEquip();

					maskOffhand2H(_item);

					// Now also mask the mainhand 2H (if any) so the JS
					// inventory renderer doesn't decide "mh has 2H, oh
					// must be ghost" — which has been overriding our
					// real offhand item visually and forcing the engine
					// rollback regardless of the offhand's own state.
					local existingMh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
					if (existingMh != null && existingMh != -1
						&& existingMh.isItemType(::Const.Items.ItemType.TwoHanded))
					{
						maskMainhand2H(existingMh, this);
					}

					actor.getSkills().update();
					actor.setDirty(true);
					return true;
				}

				_item.onEquip();
				actor.getSkills().update();
				actor.setDirty(true);
				return true;
			}

			// ---------------- Existing 1H melee → offhand path -----------
			if (_item.getSlotType() == ::Const.ItemSlot.Mainhand
				&& _item.getBlockedSlotType() == null)
			{
				local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
				local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);

				if (mh != null
					&& oh == null
					// Don't dual-wield over a thrown-weapon mainhand (player is
					// in a ranged loadout — the mainhand isn't really "occupied"
					// in melee terms).
					&& !mh.isItemType(::Const.Items.ItemType.RangedWeapon)
					// Item must not already be equipped somewhere else.
					&& _item.getCurrentSlotType() == ::Const.ItemSlot.None)
				{
					// Note: previous versions had a `!this.hasBlockedSlot(Offhand)`
					// guard here. That check evaluated true whenever the mainhand
					// 2H had its canonical BlockedSlotType=Offhand and the engine
					// had stamped a -1 ghost into the offhand cell — which is
					// THE standard state for a 2H bro and exactly the state in
					// which we want this branch to fire. The guard was rejecting
					// every legitimate dual-wield equip onto a 2H bro. Removed.
					// The maskMainhand2H call below clears that ghost.

					// Actor must own the perk to use this slot.
					if (actorOK && actor.getSkills().hasSkill(TwoWeaponPerkID))
					{
						// If mainhand is a 2H (Huge bro 2H+1H combo), mask
						// it BEFORE we place. The mask helper also clears
						// the -1 offhand ghost vanilla 2H equip left behind,
						// so the slot is free for our placement.
						if (mh.isItemType(::Const.Items.ItemType.TwoHanded)
							&& mh.m.BlockedSlotType != null)
						{
							maskMainhand2H(mh, this);
						}

						this.m.Items[::Const.ItemSlot.Offhand][0] = _item;
						_item.setContainer(this);
						_item.setCurrentSlotType(::Const.ItemSlot.Offhand);

						_item.onEquip();
						actor.getSkills().update();
						actor.setDirty(true);
						return true;
					}
				}
			}

			return origEquip.call(this, _item);
		}

		// unequip() — handles the perk-offhanded case (1H melee whose
		// m.SlotType=Mainhand currently sits in Offhand). Vanilla unequip()
		// looks at item.m.SlotType (Mainhand) and tries to clear the
		// mainhand slot, missing the actual placement. Mirrors Legends.
		local origUnequip = cls.unequip;
		cls.unequip = function( _item )
		{
			if (_item == null || _item == -1) return null;

			// ---- Hacked mainhand 2H mask - cascade unequip first ----
			// User-stated requirement: unequipping the mainhand in a
			// dual-wield setup should clear the offhand too, **putting
			// it into the bag** rather than dropping the reference on
			// the floor. Pre-check: we need TWO free bag slots — one
			// for the offhand item that we'll bag here, and one for
			// the mainhand item that the vanilla character-screen
			// handler will try to bag right after us. If there isn't
			// enough room we refuse the entire operation: both items
			// stay equipped, neither is lost. The user has to free
			// space in the bag first. (User-reported edge case in
			// v1.5.70 where the offhand item disappeared because the
			// bag was full.)
			//
			// Order when we DO cascade: cascade-unequip oh first. Its
			// offhand-2h / 1h-in-offhand branch detects the mh_mask
			// sentinel and runs unmaskMainhand2H(mh, this) which both
			// restores the canonical mh fields AND re-inserts the -1
			// offhand ghost. Then we fall through to vanilla unequip
			// on the mh itself, which will clear that ghost on the way
			// out.
			if ("bp_aug_huge_mh_mask" in _item.m
				&& _item.m.bp_aug_huge_mh_mask
				&& _item.getCurrentSlotType() == ::Const.ItemSlot.Mainhand)
			{
				local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
				if (oh != null && oh != -1)
				{
					// Need bag space for both oh (here) and mh (vanilla
					// addToBag after us). If not available, abort the
					// entire unequip — both items stay equipped, neither
					// is lost. Returning false from this hook means
					// origUnequip never runs; mh.CurrentSlotType stays
					// Mainhand; vanilla's subsequent addToBag(mh) bails
					// with "already placed somewhere else"; user sees
					// nothing happened.
					if (countBagFreeSlots(this) < 2)
					{
						return false;
					}

					this.unequip(oh);     // recurses; oh's branch unmasks mh
					this.addToBag(oh);    // bag space verified, succeeds
				}

				// Defensive: if the cascade didn't unmask mh (e.g. oh
				// was absent), restore now.
				if ("bp_aug_huge_mh_mask" in _item.m && _item.m.bp_aug_huge_mh_mask)
				{
					unmaskMainhand2H(_item, this);
				}
				// Fall through to vanilla unequip for the mh itself.
			}

			// ---- Hacked 2H-in-offhand (Huge perk dual-wield) -------
			// Detected via the sentinel m.bp_aug_huge_offhand_2h we set on
			// equip. Unequip removes the item from offhand directly (the
			// item lives in m.Items[Offhand] but its m.SlotType also says
			// Offhand, so vanilla unequip would handle the find but would
			// not restore the canonical 2H markers afterwards). Restore
			// SlotType=Mainhand, BlockedSlotType=Offhand, ItemType
			// |= TwoHanded, sentinel=false — putting the item back to its
			// original shape so it works normally in the bag, stash, or on
			// a different bro.
			if ("bp_aug_huge_offhand_2h" in _item.m
				&& _item.m.bp_aug_huge_offhand_2h
				&& _item.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
			{
				if (this.getItemAtSlot(::Const.ItemSlot.Offhand) == _item)
				{
					_item.onUnequip();
					_item.setContainer(null);
					_item.setCurrentSlotType(::Const.ItemSlot.None);
					this.m.Items[::Const.ItemSlot.Offhand][0] = null;

					unmaskOffhand2H(_item);

					// Offhand is now empty. If the mainhand still carries
					// the mh mask (e.g. unequip was called directly on
					// the offhand without going through the mh cascade),
					// restore the mh too.
					local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
					if (mh != null && mh != -1
						&& "bp_aug_huge_mh_mask" in mh.m
						&& mh.m.bp_aug_huge_mh_mask)
					{
						unmaskMainhand2H(mh, this);
					}

					local actor = this.m.Actor;
					if (actor != null && !::MSU.isNull(actor) && actor.isAlive())
					{
						actor.getSkills().update();
						actor.setDirty(true);
					}
					return true;
				}
				return false;
			}

			if (_item.getSlotType() == ::Const.ItemSlot.Mainhand
				&& _item.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
			{
				if (this.getItemAtSlot(::Const.ItemSlot.Offhand) == _item)
				{
					_item.onUnequip();
					_item.setContainer(null);
					_item.setCurrentSlotType(::Const.ItemSlot.None);
					this.m.Items[::Const.ItemSlot.Offhand][0] = null;

					local actor = this.m.Actor;
					if (actor != null && !::MSU.isNull(actor) && actor.isAlive())
					{
						// Offhand emptied — if mainhand 2H is masked,
						// restore now.
						local mh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
						if (mh != null && mh != -1
							&& "bp_aug_huge_mh_mask" in mh.m
							&& mh.m.bp_aug_huge_mh_mask)
						{
							unmaskMainhand2H(mh, this);
						}

						// Re-equip the mainhand so any shared skill instances
						// that the offhand provided get re-attached.
						if (mh != null)
						{
							mh.onUnequip();
							mh.onEquip();
						}
						actor.getSkills().update();
					}
					return true;
				}
				return false;
			}

			local result = origUnequip.call(this, _item);

			// If the user just took the mainhand off and our 1H melee is in
			// the offhand, re-stamp it via onUnequip+onEquip so any shared
			// skill instances get re-attached correctly to the actor.
			if (result
				&& _item.getSlotType() == ::Const.ItemSlot.Mainhand
				&& this.m.Actor != null && !::MSU.isNull(this.m.Actor)
				&& this.m.Actor.isAlive())
			{
				local oh = this.getItemAtSlot(::Const.ItemSlot.Offhand);
				if (oh != null && isPerkOffhanded(oh))
				{
					oh.onUnequip();
					oh.onEquip();
				}
			}

			return result;
		}

		// ===================================================================
		// cls.swap hook — block engine fallback after JS validator rollback.
		//
		// When the JS character-screen validator at
		// character_screen_datasource.js:909 rejects our 2H-in-offhand
		// placement, the engine falls back to vanilla swap() to "fix" the
		// state: unequip the original mainhand, addToBag it, removeFromBag
		// the new item, equip the new item — landing it in mainhand
		// instead of offhand and dragging the old mainhand to the bag.
		//
		// That fallback is exactly the "weapon replaces mainhand, old
		// mainhand falls to bag, no dual-wield" behavior the user
		// reported. We can't suppress the validator itself (it's in JS),
		// but we CAN refuse the fallback swap when we detect it.
		//
		// Detection: if either side of the swap carries our
		// bp_aug_huge_offhand_2h sentinel, this is the rollback path —
		// abort.
		// ===================================================================
		local origSwap = cls.swap;
		cls.swap = function( _itemA, _itemB )
		{
			local taggedA = _itemA != null && _itemA != -1
				&& "bp_aug_huge_offhand_2h" in _itemA.m
				&& _itemA.m.bp_aug_huge_offhand_2h;
			local taggedB = _itemB != null && _itemB != -1
				&& "bp_aug_huge_offhand_2h" in _itemB.m
				&& _itemB.m.bp_aug_huge_offhand_2h;

			// Also refuse the engine's swap() fallback when it touches one of our
			// perk-offhanded 1H weapons. That fallback fires after a refused / no-op
			// equip and would otherwise shove the incoming weapon into the mainhand,
			// breaking the "bag full -> nothing happens" rule.
			local perkA = _itemA != null && _itemA != -1 && isPerkOffhanded(_itemA);
			local perkB = _itemB != null && _itemB != -1 && isPerkOffhanded(_itemB);

			if (taggedA || taggedB || perkA || perkB)
			{
				return false;
			}

			return origSwap.call(this, _itemA, _itemB);
		};

		// onDeserialize override — Legends-style.
		// Detects "slot=Offhand AND item is a 1H melee mainhand-class weapon"
		// and places the item directly into m.Items[Offhand][0], bypassing
		// vanilla equip() validation.
		//
		// Also runs a "MIGRATION" pass: if a save was made by 1.5.8/1.5.10
		// (when we mutated m.SlotType=Offhand), the item arrives with
		// m.SlotType=Offhand. We revert it to Mainhand so the runtime no
		// longer relies on the mutation.
		cls.onDeserialize = function( _in )
		{
			this.m.UnlockedBagSlots = _in.readU8();

			local numItems = _in.readU8();
			for (local i = 0; i < numItems; ++i)
			{
				local slotType = _in.readU8();
				local item = ::new(::IO.scriptFilenameByHash(_in.readI32()));
				item.onDeserialize(_in);

				// MIGRATION: if a 1H melee weapon arrives with the legacy
				// m.SlotType=Offhand mutation (saved by 1.5.8 / 1.5.10),
				// revert to Mainhand. The new architecture identifies these
				// items by slot location, not by m.SlotType.
				if (item.m.SlotType == ::Const.ItemSlot.Offhand
					&& isOneHandedMeleeWeaponClass(item))
				{
					item.m.SlotType = ::Const.ItemSlot.Mainhand;
				}

				local placed = false;

				if (slotType == ::Const.ItemSlot.Bag)
				{
					placed = this.addToBag(item);
				}
				else if (slotType == ::Const.ItemSlot.Offhand
					&& isOneHandedMeleeWeaponClass(item))
				{
					// Perk-offhanded weapon: place directly into the offhand
					// slot, bypassing equip() validation.
					this.m.Items[::Const.ItemSlot.Offhand][0] = item;
					item.setContainer(this);
					item.setCurrentSlotType(::Const.ItemSlot.Offhand);
					item.onEquip();
					placed = true;
				}
				else if (slotType == ::Const.ItemSlot.Offhand
					&& ::MSU.isKindOf(item, "weapon")
					&& item.isItemType(::Const.Items.ItemType.Weapon)
					&& item.isItemType(::Const.Items.ItemType.MeleeWeapon)
					&& !item.isItemType(::Const.Items.ItemType.RangedWeapon))
				{
					// 2H melee weapon in offhand (Huge dual-wield, v1.5.27+).
					// Save format options:
					//   (a) vanilla item.onSerialize wrote canonical fields,
					//       so the loaded item has m.SlotType=Mainhand,
					//       m.BlockedSlotType=Offhand, TwoHanded bit set.
					//   (b) our runtime masquerade was serialized too —
					//       m.SlotType=Offhand, BlockedSlotType=null,
					//       TwoHanded bit cleared, sentinel present.
					// Either way, we re-apply the masquerade so runtime
					// state is consistent, then direct-place. (maskOffhand2H
					// is idempotent: clearing an already-cleared bit is a
					// no-op, etc.)
					maskOffhand2H(item);
					this.m.Items[::Const.ItemSlot.Offhand][0] = item;
					item.setContainer(this);
					item.setCurrentSlotType(::Const.ItemSlot.Offhand);
					item.onEquip();
					placed = true;

					// If the mainhand has already been deserialized and
					// is a 2H, mask it too — the JS UI and our cls.equip
					// hook both rely on the matched mh+oh masquerade.
					local existingMh = this.getItemAtSlot(::Const.ItemSlot.Mainhand);
					if (existingMh != null && existingMh != -1
						&& existingMh.isItemType(::Const.Items.ItemType.TwoHanded)
						&& existingMh.m.BlockedSlotType != null)
					{
						maskMainhand2H(existingMh, this);
					}
				}
				else
				{
					placed = this.equip(item);
				}

				// LAST-RESORT: don't drop perk-eligible 1H melees on the floor.
				// If placement failed but offhand is free, force-place it
				// rather than overflow.
				if (!placed
					&& isOneHandedMeleeWeaponClass(item)
					&& this.m.Items[::Const.ItemSlot.Offhand][0] == null)
				{
					this.m.Items[::Const.ItemSlot.Offhand][0] = item;
					item.setContainer(this);
					item.setCurrentSlotType(::Const.ItemSlot.Offhand);
					item.onEquip();
					placed = true;
				}

				if (!placed)
				{
					try {
						::World.Assets.getOverflowItems().push(item);
					} catch (e) {
						// Overflow stash unavailable (e.g. tactical pre-init).
					}
				}
			}
		}
	});

	// Hook items/weapons/weapon — fix the "right-hand sprite disappears on
	// settlement entry / save-load" symptom.
	//
	// Root cause: vanilla weapon.updateAppearance(), setBloodied() and
	// onUnequip() all decide which appearance brush slot to paint based on
	// `this.m.SlotType` (the class-declared slot), NOT on
	// `getCurrentSlotType()` (where the item actually is). For our
	// perk-offhanded item — m.SlotType=Mainhand, currently in the Offhand
	// slot — they paint into appearance.Weapon (mainhand brush), wiping
	// the actual mainhand item's sprite. v1.5.12 only post-fixed onEquip,
	// which missed setBloodied calls (combat exit, settlement entry), the
	// onUnequip path, and any other future vanilla call that triggers
	// updateAppearance. v1.5.13 replaces these three methods entirely so
	// they branch on getCurrentSlotType() instead.
	//
	// Same idea Legends uses (see legends/hooks/items/weapons/weapon.nut).
	::mods_hookExactClass("items/weapons/weapon", function(cls) {

		// FIX BUG 1 (v1.5.13) — full replacement of vanilla updateAppearance.
		// Logic mirrors vanilla but reads getCurrentSlotType() to pick the
		// brush slot, so the perk-offhand item paints `appearance.Shield`
		// regardless of m.SlotType still saying Mainhand.
		cls.updateAppearance = function()
		{
			if (!this.isEquipped()) return;
			local container = this.getContainer();
			if (container == null) return;
			local app = container.getAppearance();
			if (app == null) return;

			local slot = this.getCurrentSlotType();
			local changed = false;

			if (this.m.ShowArmamentIcon)
			{
				if (slot == ::Const.ItemSlot.Offhand)
				{
					changed = app.Shield != this.m.ArmamentIcon;
					app.Shield = this.m.ArmamentIcon;
				}
				else
				{
					changed = app.Weapon != this.m.ArmamentIcon;
					app.Weapon = this.m.ArmamentIcon;
					app.TwoHanded = this.m.BlockedSlotType != null;
				}
			}
			else if (slot == ::Const.ItemSlot.Offhand)
			{
				changed = app.Shield != "";
				app.Shield = "";
			}
			else
			{
				changed = app.Weapon != "";
				app.Weapon = "";
				app.TwoHanded = false;
			}

			if (changed) container.updateAppearance();
		}

		// FIX BUG 1 (v1.5.13) — full replacement of vanilla setBloodied.
		// Vanilla writes appearance.Weapon directly when m.SlotType !=
		// Offhand, bypassing updateAppearance() and our hook. We reproduce
		// the exact logic but route through getCurrentSlotType().
		cls.setBloodied = function( _isBloodied )
		{
			if (_isBloodied == this.m.IsBloodied) return;
			this.m.IsBloodied = _isBloodied;

			if (!this.m.ShowArmamentIcon) return;
			local container = this.getContainer();
			if (container == null) return;
			local app = container.getAppearance();
			if (app == null) return;

			local slot = this.getCurrentSlotType();
			local hasBloodBrush = _isBloodied && this.doesBrushExist(this.m.ArmamentIcon + "_bloodied");
			local brush = hasBloodBrush ? this.m.ArmamentIcon + "_bloodied" : this.m.ArmamentIcon;

			if (slot == ::Const.ItemSlot.Offhand)
			{
				app.Shield = brush;
			}
			else
			{
				app.Weapon = brush;
			}

			container.updateAppearance();
		}

		// FIX BUG 1 (v1.5.13) — full replacement of vanilla onUnequip.
		// Vanilla clears appearance.Weapon when m.SlotType != Offhand, so
		// for our perk-offhand item it would wipe the mainhand brush slot
		// while in fact we need to clear appearance.Shield (the offhand
		// visual slot the item was actually occupying).
		cls.onUnequip = function()
		{
			this.m.IsBloodied = false;
			this.item.onUnequip();

			if (this.m.ShowArmamentIcon)
			{
				local container = this.getContainer();
				if (container != null)
				{
					local app = container.getAppearance();
					if (app != null)
					{
						local slot = this.getCurrentSlotType();
						if (slot == ::Const.ItemSlot.Offhand)
						{
							app.Shield = "";
						}
						else
						{
							app.Weapon = "";
							app.TwoHanded = false;
						}
					}
					container.updateAppearance();
				}
			}
		}

		// FIX: offhand weapon must NOT contribute its properties to the
		// character sheet (_properties — reach, damage display, etc.).
		// Vanilla weapon.onUpdateProperties runs for BOTH equipped weapons
		// and sums all values. We skip the call for the perk-offhanded
		// weapon so only the mainhand affects tooltips, reach and display.
		// Skill damage (Chop, etc.) reads from the item at attack time and
		// is unaffected.
		local origOnUpdateProperties = cls.onUpdateProperties;
		cls.onUpdateProperties = function( _properties )
		{
			if (isPerkOffhanded(this)) return;
			origOnUpdateProperties.call(this, _properties);
		}
	});

	// -------------------------------------------------------------------------------
	// 4c-ter. Report the truth for isItemType(TwoHanded) on a masked 2H weapon.
	//
	//   maskOffhand2H / maskMainhand2H clear the TwoHanded bit from m.ItemType so
	//   the JS character screen accepts a two-hander in the offhand slot. Side
	//   effect: every perk that gates on weapon.isItemType(TwoHanded) — RF's
	//   Leverage, Whirling Death, Juggernaut, Bone Breaker, Concussive Strikes and
	//   any others — then sees a Huge bro's two-handers as one-handed and does
	//   nothing. We restore the truth at the method level ONLY (a masked weapon is
	//   flagged by its sentinel), while leaving the serialized m.ItemType number
	//   untouched, so the JS masquerade is unaffected. The mod's own equip/swap/mask
	//   logic already guards masked items by sentinel (or runs on the clean incoming
	//   item before masking), so it is not disturbed by this. Only the TwoHanded
	//   query is special-cased; every other type falls through unchanged.
	//   NOTE: hooked on items/item (where isItemType is actually defined) — hooking
	//   items/weapons/weapon throws "index 'isItemType' does not exist" because the
	//   method is inherited there, not an own member. The sentinels only ever sit on
	//   our masked weapons, so non-weapon items fall straight through.
	::mods_hookExactClass("items/item", function(cls) {
		if (!("isItemType" in cls)) return;
		local origIsItemType = cls.isItemType;
		cls.isItemType = function( ... )
		{
			if (vargv.len() >= 1
				&& vargv[0] == ::Const.Items.ItemType.TwoHanded
				&& ((("bp_aug_huge_offhand_2h" in this.m) && this.m.bp_aug_huge_offhand_2h)
				 || (("bp_aug_huge_mh_mask" in this.m) && this.m.bp_aug_huge_mh_mask)))
			{
				return true;
			}
			local args = [this];
			foreach (a in vargv) args.push(a);
			return origIsItemType.acall(args);
		}
	});

	// -------------------------------------------------------------------------------
	// 4d. Huge / Tiny traits — visual scaling + Two-Weapon Fighter interaction.
	//
	//   Player request (v1.5.27): a bro with the vanilla Huge trait should
	//   appear ~8% larger on the tactical sprite and, in conjunction with
	//   Two-Weapon Fighter, be allowed to wield a two-handed weapon in EACH
	//   hand. A bro with the vanilla Tiny trait should appear ~8% smaller
	//   and never be allowed to wield a two-handed weapon at all (even with
	//   Two-Weapon Fighter, even in just one hand).
	//
	//   Visual side: handled here by hooking trait_huge / trait_tiny and
	//   setting per-sprite Scale on the actor every onUpdate tick. We try
	//   each known player sprite layer and ignore failures (some layers do
	//   not exist on enemy actors). 1.08x and 0.92x land squarely in the
	//   "noticeable but not absurd" zone.
	//
	//   Mechanical side: handled in the item_container.equip override below
	//   AND in tryDualWieldEquip — search for "HUGE" / "TINY" comments.
	// -------------------------------------------------------------------------------
	local SizeScale = {
		Huge = 1.10,
		Tiny = 0.90
	};

	// ALL human/player sprite layers from human.nut onInit (lines 502-552) +
	// player.nut. Listed in approximate draw order, top-to-bottom in the
	// vanilla addSprite chain. Scaling each one keeps the bro visually
	// proportional. We deliberately exclude status-icon sprites (miniboss,
	// status_hex, status_sweat, status_stunned, status_rooted*, shield_icon,
	// arms_icon, morale) — those are gameplay overlays sized independently.
	local SizedSpriteLayers = [
		"background", "socket", "quiver",
		"body", "tattoo_body", "scar_body", "injury_body",
		"armor", "surcoat", "armor_upgrade_back",
		"bandage_1", "bandage_2", "bandage_3",
		"shaft",
		"head", "eye_rings", "closed_eyes",
		"tattoo_head", "scar_head",
		"injury",
		"permanent_injury_1", "permanent_injury_2",
		"permanent_injury_3", "permanent_injury_4",
		"beard", "hair", "helmet", "helmet_damage",
		"accessory", "accessory_special", "beard_top",
		"armor_upgrade_front",
		"body_blood", "dirt"
	];

	// Apply the visual scale to a tactical actor.
	//
	// Findings from decompiled scripts/entity/tactical/{actor,human,player,spider}.nut:
	//
	//   * spider.setSize(_s) is plain Squirrel: sets m.Size + getSprite(layer).Scale
	//     for each body sprite — body, head, legs_back, legs_front, injury,
	//     status_rooted. THE TACTICAL RENDERER DOES honour sprite.Scale on body
	//     sprites — spider is proof. Earlier hypothesis that the renderer
	//     ignored Scale for body was wrong.
	//
	//   * human entity onInit (human.nut:493) ALSO sets a sprite Scale itself
	//     (status_rooted.Scale = 0.55 at line 554) and that works visually.
	//
	//   * setSize() and m.Size do NOT exist on actor/human/player — only spider
	//     defines them. We still try them in case a Reforged or third-party
	//     hook adds them; harmless if missing.
	//
	// So the working approach for human/player is: iterate every body/clothing
	// sprite that human.onInit adds, and set .Scale on each.
	local function applyActorScale( _actor, _scale )
	{
		// Disabled: writing sprite.Scale on every onUpdate clashes with native TacticalShaker attack lunge animations
		// (causing Huge/Tiny actors to pulse in/out on every attack) and Pale Sovereign undead tier scales.
		return;
	}

	// Reusable: check the actor's trait list and apply the right scale.
	local function applyTraitScale( _actor )
	{
		if (_actor == null || ::MSU.isNull(_actor)) return;
		local skills = _actor.getSkills();
		if (skills == null) return;
		if (skills.hasSkill("trait.huge"))      applyActorScale(_actor, SizeScale.Huge);
		else if (skills.hasSkill("trait.tiny")) applyActorScale(_actor, SizeScale.Tiny);
	}

	// -------- TRAIT-LEVEL hook: handles character / party screen ----------
	// Hook each trait's onUpdate. Property recomputations on the world map
	// (including viewing the character screen) fire this — that's what made
	// the paper-doll bust scale correctly in v1.5.28.
	//
	// We intentionally do NOT hook onAdded: vanilla huge_trait / tiny_trait
	// don't override it (they inherit from scripts/skills/skill), so
	// `cls.onAdded` throws "index does not exist" — Squirrel's table access
	// does not walk inheritance. onUpdate is sufficient.
	::mods_hookExactClass("skills/traits/huge_trait", function(cls) {
		local origOnUpdate = cls.onUpdate;
		cls.onUpdate = function( _properties ) {
			origOnUpdate.call(this, _properties);
			applyActorScale(this.getContainer().getActor(), SizeScale.Huge);
		}

		// Append a line to the trait's tooltip describing the 2H interaction.
		// Reforged already wraps getTooltip on this class (adds the +1 Reach
		// entry at id=11); our mod queues after Reforged so `cls.getTooltip`
		// here IS Reforged's wrapper. The chain becomes:
		//   vanilla getTooltip -> +1 Reach (Reforged) -> 2H rule (us).
		local origGetTooltip = cls.getTooltip;
		cls.getTooltip = function() {
			local ret = origGetTooltip.call(this);
			ret.push({
				id = 50,
				type = "text",
				icon = "ui/icons/special.png",
				text = "体型巨大的角色若拥有[color=" + ::Const.UI.Color.PositiveValue
					+ "]双武器斗士[/color]特技，便可在[color=" + ::Const.UI.Color.PositiveValue
					+ "]每只手[/color]中各自装备一把双手近战武器。"
			});
			return ret;
		}
	});

	::mods_hookExactClass("skills/traits/tiny_trait", function(cls) {

		// --------------------- weapon-list predicates ---------------------
		// Bound to cls so they're real methods reachable as
		// `this.isTinyMeleeWeapon(...)` inside the wrapped onUpdate below.
		//
		// Squirrel gotcha: writing a NEW slot on a class requires the
		// new-slot operator `<-`. Plain `cls.X = value` is ASSIGNMENT and
		// only works for an already-existing slot — otherwise the engine
		// throws "the index 'X' does not exist" (1.5.37 crash).
		cls.isTinyMeleeWeapon <- function( _item ) {
			local id = _item.getID();
			switch (id)
			{
				case "weapon.knife":
				case "weapon.dagger":
				case "weapon.goblin_notched_blade":
				case "weapon.rondel_dagger":
				case "weapon.qatal_dagger":
				case "weapon.short_sword":
				case "weapon.cruel_falchion":
				case "weapon.ancient_sword":
				case "weapon.fencing_sword":
				case "weapon.hatchet":
				case "weapon.hand_axe":
				case "weapon.axe":
				case "weapon.barbarian_axe":
				case "weapon.military_pick":
				case "weapon.wooden_stick":
				case "weapon.bludgeon":
				case "weapon.barbarian_mace":
				case "weapon.nomad_mace":
				case "weapon.goblin_staff":
				case "weapon.morning_star":
				case "weapon.light_southern_mace":
				case "weapon.heavy_southern_mace":
				case "weapon.mace":
					return true;
			}
			return false;
		};

		cls.isTinyRangedWeapon <- function( _item ) {
			local id = _item.getID();
			switch (id)
			{
				case "weapon.light_crossbow":
				case "weapon.short_bow":
				case "weapon.wonky_bow":
				case "weapon.goblin_bow":
				case "weapon.goblin_heavy_bow":
					return true;
			}
			// Любой гоблинский лук, включая famed/именные: их ID отличается
			// (weapon.named_goblin_heavy_bow и т.п.), поэтому точного совпадения выше
			// нет. Гейтим типом Bow — не-луки и гоблинские НЕ-луки (фальшион, пика) не
			// попадут; арбалеты тоже (у них отдельный WeaponType.Crossbow).
			if (_item.isWeaponType(::Const.Items.WeaponType.Bow)
				&& ("" + id).tolower().find("goblin") != null)
				return true;
			return false;
		};

		local origOnUpdate = cls.onUpdate;
		cls.onUpdate = function( _properties ) {
			origOnUpdate.call(this, _properties);

			// Always-on: sprite scale.
			local actor = this.getContainer().getActor();
			applyActorScale(actor, SizeScale.Tiny);

			// Tiny Weapon Specialist: +5 Melee Skill on light melee mainhand,
			// +5 Ranged Skill on light ranged mainhand.
			if (actor == null || ::MSU.isNull(actor)) return;
			local mh = actor.getMainhandItem();
			if (mh == null) return;
			if (!mh.isItemType(::Const.Items.ItemType.Weapon)) return;

			if (this.isTinyMeleeWeapon(mh))
			{
				_properties.MeleeSkill += 5;
			}
			else if (this.isTinyRangedWeapon(mh))
			{
				_properties.RangedSkill += 5;
			}
		}

		local origGetTooltip = cls.getTooltip;
		cls.getTooltip = function() {
			local ret = origGetTooltip.call(this);
			ret.push({
				id = 50,
				type = "text",
				icon = "ui/icons/special.png",
				text = "体型微小的角色无法使用[color=" + ::Const.UI.Color.NegativeValue
					+ "]双手近战武器[/color]（如巨剑、长柄战锤、重型锤等），但可以正常使用双手[color="
					+ ::Const.UI.Color.PositiveValue + "]远程武器[/color]（弓、弩及重型投掷武器）。"
			});
			ret.push({
				id = 60,
				type = "text",
				icon = "ui/icons/melee_skill.png",
				text = "装备轻型近战武器（小刀、匕首、短剑、手斧、轻型钉头锤等）时获得[color=" + ::Const.UI.Color.PositiveValue + "]+5近战技能[/color]。"
			});
			ret.push({
				id = 61,
				type = "text",
				icon = "ui/icons/ranged_skill.png",
				text = "装备轻型远程武器（轻弩、短弓、猎弓、哥布林弓）时获得[color=" + ::Const.UI.Color.PositiveValue + "]+5远程技能[/color]。"
			});
			return ret;
		}
	});

	// -------- ENTITY-LEVEL hook: handles tactical battle map --------------
	// On battle entry the engine constructs FRESH tactical player entities
	// and only THEN reattaches the skill container. By the time vanilla's
	// onCombatStart line `this.m.Skills.update()` (player.nut:766) fires our
	// trait.onUpdate, the body/head sprites already exist and our scale
	// SHOULD stick — but to be safe we also reapply at the end of
	// onCombatStart, after the vanilla flow finishes, so any subsequent
	// engine-level sprite touch can't reset us silently.
	::mods_hookExactClass("entity/tactical/player", function(cls) {
		local origOnCombatStart = cls.onCombatStart;
		cls.onCombatStart = function() {
			origOnCombatStart.call(this);
			applyTraitScale(this);
		}
	});

	// And on combat finish, ensure scale is reapplied for the world-map view.
	::mods_hookExactClass("entity/tactical/player", function(cls) {
		local origOnCombatFinished = cls.onCombatFinished;
		cls.onCombatFinished = function() {
			origOnCombatFinished.call(this);
			applyTraitScale(this);
		}
	});

	// -------------------------------------------------------------------------------

	// FIX: when the player equips a throwing weapon (1H + RangedWeapon)
	// to mainhand while a 1H melee occupies the offhand, the 1H melee should
	// drop into the inventory — switching to a thrown loadout implies "free
	// your hands for ranged play." Vanilla doesn't unequip the offhand on its
	// own here because throwing weapons don't block offhand (BlockedSlotType
	// is null, exactly so you can carry a shield).
	local function dropPerkOffhandIfRangedIncoming( _entity, _newItem )
	{
		if (_newItem == null) return;
		if (!_newItem.isItemType(::Const.Items.ItemType.RangedWeapon)) return;
		if (_newItem.getSlotType() != ::Const.ItemSlot.Mainhand) return;

		local inventory = _entity.getItems();
		local oh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);
		if (oh == null) return;
		// Only drop if it's our perk's offhand placement (1H melee in offhand).
		if (!isPerkOffhanded(oh)) return;

		// SPEC-aligned: stow the displaced offhand weapon in the BRO'S BAG only
		// (unlocked slots). If there is no usable free bag slot, leave the offhand
		// weapon equipped rather than losing it — a ranged loadout simply won't
		// auto-clear the offhand when there is nowhere to put the weapon.
		// No usable bag slot -> keep the offhand weapon equipped rather than lose it.
		if (countBagFreeSlots(inventory) <= 0) return;
		if (inventory.unequip(oh) == false) return;   // our hook detaches + cleans skills
		inventory.addToBag(oh);
	}

	// Wraps a call to `_origFn(_data)` (vanilla character_screen handler).
	// Vanilla decides what to do based on sourceItem.getSlotType() — for our
	// 1H melee that's Mainhand, so vanilla unequips the existing mainhand
	// and tries to equip the new item INTO the mainhand slot. The result:
	// the existing mainhand goes to bag, the new weapon takes its place,
	// and the offhand stays empty — not what the player wants.
	//
	// Trick: temporarily flip sourceItem.m.SlotType to Offhand for the
	// duration of the vanilla call. Now vanilla's helper_queryEquipmentTargetItems
	// takes the "Offhand source" branch (firstItem = current offhand =
	// null, slotsNeeded=1), skips the unequip(mainhand) step entirely,
	// and calls inventory.equip(sourceItem) which places it into Offhand
	// because m.SlotType=Offhand matches the slot key.
	//
	// We revert the mutation right after the call so it never persists in
	// the item's permanent state — saves stay clean, character behaves
	// naturally outside the offhand slot.
	local function tryDualWieldEquip( _origFn, _self, _data, _resolveSourceItem )
	{
		local entity = ::Tactical.getEntityByID(_data[0]);
		if (entity == null || !entity.isPlayerControlled())
			return _origFn.call(_self, _data);

		local sourceItem = _resolveSourceItem(_self, entity, _data);
		if (sourceItem == null)
			return _origFn.call(_self, _data);

		// Eligibility: must be a 1H melee weapon — or, for a Huge bro, a 2H
		// melee weapon (v1.5.27).
		if (!isOffhandableMelee(sourceItem, entity))
			return _origFn.call(_self, _data);

		// Actor must own the perk.
		if (!entity.getSkills().hasSkill(TwoWeaponPerkID))
			return _origFn.call(_self, _data);

		local inventory = entity.getItems();
		local mh = inventory.getItemAtSlot(::Const.ItemSlot.Mainhand);
		local oh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);

		local huge = entity.getSkills().hasSkill("trait.huge");

		// Pre-1.5.27 saves: a Huge bro who already had a 2H in mainhand
		// under vanilla rules carries a stale -1 marker in the offhand slot.
		// Clear it so the new dual-wield path can proceed. (v1.5.72: this
		// also runs in regular play now that our cls.equip stamps the -1
		// ghost on canonical-2H mainhand placement.)
		if (huge
			&& inventory.hasBlockedSlot(::Const.ItemSlot.Offhand)
			&& mh != null
			&& mh.isItemType(::Const.Items.ItemType.TwoHanded)
			&& mh.isItemType(::Const.Items.ItemType.MeleeWeapon))
		{
			inventory.m.Items[::Const.ItemSlot.Offhand][0] = null;
			oh = null;  // refresh local — we just cleared the cell
		}

		// BUG1 ROOT FIX (v1.5.80): offhand already occupied by OUR perk weapon.
		//
		// The log showed the heavy form of bug #1: dragging a new weapon onto an
		// already-occupied offhand. Previously this fell straight through to the
		// vanilla _origFn (oh != null below), which knows nothing about our
		// masked offhand item: it evicts it without going through our cls.unequip,
		// so the old offhand weapon's attack skills are NEVER removed from the
		// skill container. They pile up as orphans (itemSlot=none), one of them
		// ends up pointing at a -1 ghost, and the UI data helper crashes with
		// "the index '-1' does not exist", jamming equip/unequip.
		//
		// Fix: if the offhand currently holds one of our perk-offhanded weapons,
		// unequip it THROUGH our own cls.unequip first (which removes its skills,
		// clears the mask, and frees the cell). Then fall through to the normal
		// placement path for the incoming weapon. Skip if the incoming item IS
		// the current offhand (no-op drag onto itself).
		if (oh != null && oh != sourceItem && isPerkOffhanded(oh))
		{
			// Both hands are occupied and the offhand holds one of our perk-placed
			// 1H weapons. Where the displaced offhand weapon can land decides the
			// outcome (per spec): it goes to the bro's own bag; if there is no
			// usable bag slot the click is refused; the one exception is a same-bag
			// 1H swap, where a "full" bag is not a blocker.
			local bagFree    = countBagFreeSlots(inventory);   // respects UnlockedBagSlots
			local fromBag    = sourceItem.getCurrentSlotType() == ::Const.ItemSlot.Bag;
			local incoming1H = sourceItem.isItemType(::Const.Items.ItemType.OneHanded)
				&& !sourceItem.isItemType(::Const.Items.ItemType.TwoHanded);
			local offhand1H  = oh.isItemType(::Const.Items.ItemType.OneHanded)
				&& !oh.isItemType(::Const.Items.ItemType.TwoHanded)
				&& !(("bp_aug_huge_offhand_2h" in oh.m) && oh.m.bp_aug_huge_offhand_2h);
			// Same-bag 1H swap: the incoming leaving the bag frees exactly the slot
			// the displaced offhand weapon needs (both must be plain 1H).
			local canBagSwap = fromBag && incoming1H && offhand1H;

			// Bag full and not a same-bag swap -> NO-OP: leave both hands as they
			// are and return WITHOUT falling through to vanilla (which would swap
			// the mainhand instead).
			if (bagFree <= 0 && !canBagSwap) return null;

			if (bagFree <= 0)
			{
				// Same-bag 1H swap on a full bag. Delegate the whole swap to
				// vanilla's native offhand-swap: by presenting BOTH weapons as plain
				// Offhand items for the duration of the call, vanilla evicts the
				// current offhand into the slot the incoming vacates AND serializes
				// the final bag state itself. That last part matters — re-homing the
				// displaced weapon manually AFTER the call would leave the character
				// screen's returned snapshot stale (item present in-game but missing
				// from the UI until the next action reconciles it).
				local ohSlot   = oh.m.SlotType;
				local inSlot   = sourceItem.m.SlotType;
				local ohBefore = oh;
				oh.m.SlotType = ::Const.ItemSlot.Offhand;
				sourceItem.m.SlotType = ::Const.ItemSlot.Offhand;
				local ret = null;
				try { ret = _origFn.call(_self, _data); } catch (e) {}
				oh.m.SlotType = ohSlot;
				sourceItem.m.SlotType = inSlot;

				// Safety net: should vanilla ever leave the displaced weapon
				// detached, re-home it so nothing is ever lost.
				if (ohBefore.getContainer() == null)
				{
					if (inventory.hasEmptySlot(::Const.ItemSlot.Bag)) inventory.addToBag(ohBefore);
					else if (inventory.getItemAtSlot(::Const.ItemSlot.Offhand) == null)
					{
						inventory.m.Items[::Const.ItemSlot.Offhand][0] = ohBefore;
						ohBefore.setContainer(inventory);
						ohBefore.setCurrentSlotType(::Const.ItemSlot.Offhand);
						try { ohBefore.onEquip(); } catch (e) {}
					}
				}

				// Re-attach mainhand shared skill instances + recompute so the new
				// offhand weapon's attack skills appear immediately.
				local mhNow = inventory.getItemAtSlot(::Const.ItemSlot.Mainhand);
				if (mhNow != null && mhNow != -1) { try { mhNow.onUnequip(); mhNow.onEquip(); } catch (e) {} }
				if (entity.getSkills() != null) entity.getSkills().update();
				entity.setDirty(true);
				return ret;
			}

			// Bag has room: stow the displaced weapon now, then let the flip +
			// _origFn path below place the incoming into the freed offhand.
			inventory.unequip(oh);                       // our hook: cleans skills + mask
			inventory.addToBag(oh);
			oh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);   // now free
			if (entity.getSkills() != null) entity.getSkills().update();
		}

		// Need: mainhand full (non-ranged), offhand free.
		if (mh == null || oh != null || inventory.hasBlockedSlot(::Const.ItemSlot.Offhand))
			return _origFn.call(_self, _data);
		if (mh.isItemType(::Const.Items.ItemType.RangedWeapon))
			return _origFn.call(_self, _data);

		// ---------------- HUGE + 2H source ---------------- //
		// Earlier versions (1.5.27 — 1.5.68) called inventory.equip()
		// directly here and returned a bool. The JS character-screen
		// callback at character_screen_datasource.js:909 expects an
		// OBJECT (with Brother / Stash / stashSpaceUsed keys) and rejects
		// anything else with "Failed to equip inventory item. Invalid
		// data result." — that's the source of the rollback cycle.
		//
		// Fix: route through _origFn (vanilla character_screen handler)
		// using the same SlotType-flip trick as the 1H path, plus extra
		// mainhand-2H masking. Vanilla _origFn builds the proper data
		// object for the JS callback. After _origFn returns, we stamp
		// our sentinel + keep the masqueraded fields in place so the
		// rest of our hooks (unequip, swap, etc.) still recognize the
		// item as a perk-offhanded 2H.
		if (huge && sourceItem.isItemType(::Const.Items.ItemType.TwoHanded))
		{
			local originalSlotType = sourceItem.m.SlotType;
			local originalBlockedSlot = sourceItem.m.BlockedSlotType;
			local originalItemType = sourceItem.m.ItemType;

			// Mask the source item so vanilla code treats it as a 1H
			// going to Offhand.
			sourceItem.m.SlotType = ::Const.ItemSlot.Offhand;
			sourceItem.m.BlockedSlotType = null;
			sourceItem.m.ItemType = sourceItem.m.ItemType & (~::Const.Items.ItemType.TwoHanded);

			// Mask the mainhand 2H if present — clears the -1 offhand
			// ghost vanilla 2H equip leaves behind, which would
			// otherwise make vanilla _origFn reject our placement with
			// "no vacancy in offhand".
			local mhMasked = false;
			if (mh.isItemType(::Const.Items.ItemType.TwoHanded)
				&& mh.m.BlockedSlotType != null)
			{
				maskMainhand2H(mh, inventory);
				mhMasked = true;
			}

			local ret;
			try {
				ret = _origFn.call(_self, _data);
			} catch (e) {
				// Restore source item canonical state on exception.
				sourceItem.m.SlotType = originalSlotType;
				sourceItem.m.BlockedSlotType = originalBlockedSlot;
				sourceItem.m.ItemType = originalItemType;
				if (mhMasked) unmaskMainhand2H(mh, inventory);
				throw e;
			}

			// Verify the source item actually landed in offhand. If
			// vanilla _origFn failed (e.g. cross-check rejected
			// something we didn't anticipate), the item is somewhere
			// else and our masquerade would be a permanent corruption.
			// Revert in that case so the item walks away canonical.
			local actualOh = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);
			if (actualOh != sourceItem)
			{
				sourceItem.m.SlotType = originalSlotType;
				sourceItem.m.BlockedSlotType = originalBlockedSlot;
				sourceItem.m.ItemType = originalItemType;
				if (mhMasked) unmaskMainhand2H(mh, inventory);
				return ret;
			}

			// Stamp our sentinel on the source item so cls.unequip's
			// hacked-offhand-2H branch recognizes it later.
			if (!("bp_aug_huge_offhand_2h" in sourceItem.m))
				sourceItem.m.bp_aug_huge_offhand_2h <- true;
			else
				sourceItem.m.bp_aug_huge_offhand_2h = true;

			// Leave m.SlotType / BlockedSlotType / ItemType in the
			// masqueraded shape — that's the perk-offhanded state.
			// They'll be restored to canonical 2H form by
			// unmaskOffhand2H when the item leaves the slot.
			//
			// NOTE (v1.5.82): do NOT call clearSkills() here. Weapon attack
			// skills are created ONCE in the weapon's create() and stored in
			// m.SkillPtrs; clearSkills() destroys those pointers and nothing
			// recreates them (create() doesn't run again), so the offhand lost
			// all its attacks (1.5.81 log: post-fix ran, attacks vanished).
			// The skills still live in the item's m.SkillPtrs after _origFn;
			// the real task is getting them transferred into the actor's skill
			// container, which is handled below by the proper container method.

			entity.getSkills().update();
			entity.setDirty(true);
			return ret;
		}

		// ---------------- 1H source: SlotType-flip + mh ghost cleanup --- //
		// Same idea as the 2H path above, but for 1H sources.
		//
		// The fix added here (v1.5.70): if the mainhand carries a
		// vanilla 2H, the offhand cell holds a -1 ghost AND the mh
		// item still has ItemType.TwoHanded set. Both make vanilla
		// _origFn refuse the placement (`m.Items[Offhand][0] == -1`
		// has no vacancy) OR return a non-object so the JS callback
		// at character_screen_datasource.js:909 bails with "Invalid
		// data result" and skips the UI refresh — leaving the 1H
		// drawn on the paperdoll but absent from the inventory slot
		// (the symptom the user reported for v1.5.69).
		//
		// Mask the mainhand 2H BEFORE _origFn runs: clears the
		// offhand ghost via maskMainhand2H and strips TwoHanded.
		// Restore on failure.
		local originalSlotType = sourceItem.m.SlotType;
		sourceItem.m.SlotType = ::Const.ItemSlot.Offhand;

		local mhMasked1H = false;
		if (mh.isItemType(::Const.Items.ItemType.TwoHanded)
			&& mh.m.BlockedSlotType != null)
		{
			maskMainhand2H(mh, inventory);
			mhMasked1H = true;
		}

		local ret;
		try {
			ret = _origFn.call(_self, _data);
		} catch (e) {
			sourceItem.m.SlotType = originalSlotType;
			if (mhMasked1H) unmaskMainhand2H(mh, inventory);
			throw e;
		}

		// Always revert SlotType to its class default (Mainhand). The item
		// is now in the offhand slot but declares itself Mainhand-class,
		// which is exactly the perk-offhanded state we want.
		sourceItem.m.SlotType = originalSlotType;

		// Verify placement landed. If it didn't (vanilla rejected for
		// some reason), revert the mh mask so we don't leave a
		// corrupt mainhand floating around.
		local actualOh1H = inventory.getItemAtSlot(::Const.ItemSlot.Offhand);
		if (actualOh1H != sourceItem)
		{
			if (mhMasked1H) unmaskMainhand2H(mh, inventory);
		}
		// Force-refresh: ensure Double Grip and other status icons recompute
		// IMMEDIATELY (otherwise the icon only appears on the next periodic
		// onUpdate tick — visible delay of several seconds).
		entity.getSkills().update();
		entity.setDirty(true);
		return ret;
	}

	::mods_hookExactClass("ui/screens/character/character_screen", function(cls) {
		// Resolver for items in the actor's bag/inventory.
		local resolveBagItem = function(_self, _entity, _data) {
			local inventory = _entity.getItems();
			if (inventory == null) return null;
			return inventory.getItemByInstanceID(_data[1]);
		};
		// Resolver for items in the world stash OR the ground (Ground inventory mode).
		local resolveStashItem = function(_self, _entity, _data) {
			local mode = _self.m.InventoryMode;
			local groundMode = ("CharacterScreen" in ::Const && "InventoryMode" in ::Const.CharacterScreen
			                     && "Ground" in ::Const.CharacterScreen.InventoryMode)
			                     ? ::Const.CharacterScreen.InventoryMode.Ground : -1;

			if (mode == groundMode)
			{
				local tile = _entity.getTile();
				if (tile == null || tile.Items == null) return null;
				local idx = _data.len() >= 3 && _data[2] != null ? _data[2] : null;
				if (idx == null || idx < 0 || idx >= tile.Items.len()) return null;
				return tile.Items[idx];
			}

			local stash = null;
			try { stash = _self.Stash; } catch (e) {}
			if (stash == null) {
				try { stash = ::World.Assets.getStash(); } catch (e) {}
			}
			if (stash == null) return null;

			local result = stash.getItemByInstanceID(_data[1]);
			if (result != null && "item" in result) result = result.item;
			return result;
		};
		local resolveGroundItem = function(_self, _entity, _data) {
			local tile = _entity.getTile();
			if (tile == null || tile.Items == null) return null;
			local id = _data[1];
			foreach (item in tile.Items) {
				if (item.getInstanceID() == id) return item;
			}
			return null;
		};

		local origBag = cls.general_onEquipBagItem;
		cls.general_onEquipBagItem = function( _data )
		{
			local entity = ::Tactical.getEntityByID(_data[0]);
			if (entity != null) {
				local item = resolveBagItem(this, entity, _data);
				dropPerkOffhandIfRangedIncoming(entity, item);
			}
			return tryDualWieldEquip(origBag, this, _data, resolveBagItem);
		}

		local origStash = cls.general_onEquipStashItem;
		cls.general_onEquipStashItem = function( _data )
		{
			local entity = ::Tactical.getEntityByID(_data[0]);
			if (entity != null) {
				local item = resolveStashItem(this, entity, _data);
				dropPerkOffhandIfRangedIncoming(entity, item);
			}
			return tryDualWieldEquip(origStash, this, _data, resolveStashItem);
		}

		local origGround = cls.tactical_onEquipGroundItem;
		cls.tactical_onEquipGroundItem = function( _data )
		{
			local entity = ::Tactical.getEntityByID(_data[0]);
			if (entity != null) {
				local item = resolveGroundItem(this, entity, _data);
				dropPerkOffhandIfRangedIncoming(entity, item);
			}
			return tryDualWieldEquip(origGround, this, _data, resolveGroundItem);
		}
	});

	// -------------------------------------------------------------------------------
	// 4b. Follow-up attack hook
	//
	//     The 15%/100% follow-up is implemented inside the perk file itself
	//     (perk_bp_aug_two_weapon_fighter.nut), via Reforged's onAnySkillExecutedFully
	//     event on the skill class. That's the proper hook point, as confirmed by the
	//     flail_spinner pattern - hooking the actor doesn't work because the event
	//     is added to skill_container, not to actor.
	// -------------------------------------------------------------------------------

	// -------------------------------------------------------------------------------
	// 4b'. Two-Weapon Fighter does NOT preserve Double Grip on the mainhand.
	//
	//     Earlier versions (≤1.5.11) overrode canDoubleGrip() to keep the
	//     mainhand's per-weapon-type Double Grip bonus active even with our
	//     1H melee in the offhand. That had two undesirable consequences:
	//       1. Bonuses were stacked on top of dual-wield, making the build
	//          strictly stronger than a single 1H mainhand build.
	//       2. The bonuses live in actor _properties (MeleeDamageMult etc.)
	//          which are shared across both hands, so the offhand follow-up
	//          ALSO benefited from the mainhand-typed Double Grip bonus —
	//          a logically inconsistent leak.
	//
	//     v1.5.12: Double Grip is now disabled while wielding two weapons.
	//     A flat +20% MeleeDamageMult is granted by the Two-Weapon Stance
	//     status effect itself (see effect_bp_aug_two_weapon_stance.nut),
	//     applying symmetrically to both hands. Vanilla canDoubleGrip()
	//     already returns false when offhand is non-empty, so we simply
	//     no longer override it.
	// -------------------------------------------------------------------------------

	// -------------------------------------------------------------------------------
	// 4c. Register the perk group in Reforged's AfterHooks bucket.
	//     Pattern from Black Pyramid's Elemental Reforged - DPF's PerkGroupIDs init
	//     happens in VeryLate, so AfterHooks is the safe place to push new groups.
	// -------------------------------------------------------------------------------
	::Reforged.QueueBucket.AfterHooks.push(function() {
		::DynamicPerks.PerkGroups.add(::new("scripts/mods/bp_aug/perk_groups/pg_bp_aug_two_weapon"));
	});

	::Reforged.QueueBucket.AfterHooks.push(function() {
		::DynamicPerks.PerkGroups.add(::new("scripts/mods/bp_aug/perk_groups/pg_hr_northern_berserker"));
	});

	::Reforged.QueueBucket.AfterHooks.push(function() {
		::DynamicPerks.PerkGroups.add(::new("scripts/mods/bp_aug/perk_groups/pg_bp_aug_martial_arts_master"));
	});

});

// -------------------------------------------------------------------------------
// Compat (Hardened + Reforged): guard HD_isEngagedInMelee against a removed actor.
//
//   Hardened's actor.HD_isEngagedInMelee (mod_hardened .../entity/tactical/actor.nut)
//   calls this.getTile().hasZoneOfControlOtherThan(...) with no placement check.
//   Right after a Retreat the actor is off the map and getTile() is a stale tile
//   whose native ZoC query HARD-CRASHES (C++, past any Squirrel try/catch) — it
//   reproduces when a skill-tooltip refresh (through MSU / quickly_swap_items)
//   recomputes ZoC on the just-retreated fighter. We short-circuit to "not
//   engaged" before the tile is ever touched, using the same "stably placed" gate
//   as the Master of Disguise hook (reads only flags/placement, never the tile).
//   Registered in its own queue AFTER Hardened so the method exists when we wrap
//   it; a harmless no-op if Hardened isn't installed (the guard skips).
// -------------------------------------------------------------------------------
::mods_queue(mod.ID, ">mod_hardened", function() {
	::mods_hookExactClass("entity/tactical/actor", function( cls ) {
		if (!("HD_isEngagedInMelee" in cls)) return;	// Hardened absent / method not here
		local origHD_isEngagedInMelee = cls.HD_isEngagedInMelee;
		cls.HD_isEngagedInMelee = function() {
			// "Stably placed" test — flags/placement only, never the tile, so it is
			// safe on a removed/dying/travelling actor. Must pass before getTile().
			if (this == null || ::MSU.isNull(this)) return false;
			if (!this.isAlive() || this.isDying()) return false;
			if (!this.isPlacedOnMap()) return false;
			if (this.m.IsMoving) return false;
			if (::Tactical.getNavigator().isTravelling(this)) return false;
			return origHD_isEngagedInMelee.call(this);
		}
	});
});