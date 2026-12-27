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
