// Two-Weapon Fighter
//
// Architecture (v1.5.8 — hybrid v1.4.9 + Legends approach):
//   When a 1H melee weapon is placed into the offhand by this perk, its
//   m.SlotType is mutated permanently to Offhand. This makes the engine
//   treat the item as a regular offhand item from then on — paperdoll
//   sprite, unequip pipeline, drag-and-drop and save/load all work natively
//   without any "ghost" artifacts.
//
//   Identifying "perk-offhanded" weapons:
//     m.SlotType == Offhand
//     AND it's a melee 1H weapon (not a shield, throwing net, banner, etc.)
//   This combination is unique to our perk — vanilla never makes a 1H melee
//   weapon m.SlotType=Offhand on its own.
//
//   When the player removes the offhand weapon (drag to bag/stash, ground
//   drop, swap, etc.), item_container.unequip() reverts m.SlotType=Mainhand
//   so the item behaves naturally outside the offhand slot.
//
//   Save/load: nothing custom. Vanilla item_container.onSerialize writes
//   slot→item mapping as-is. On load, vanilla equip() handles new saves
//   directly. Legacy 1.4.x saves (where the saved item still has
//   m.SlotType=Mainhand) are handled by our item_container.onDeserialize
//   override which places the item directly into m.Items[Offhand][0] and
//   then re-mutates m.SlotType=Offhand to bring it under the new
//   convention.

this.perk_bp_aug_two_weapon_fighter <- this.inherit("scripts/skills/skill", {
	m = {
		EffectID = "effects.bp_aug.two_weapon_stance",
		FollowUpInProgress = false,  // guard flag to prevent infinite chains
		BorrowedSkill = null,        // same-weapon dual-wield: mainhand skill lent to the offhand strike
		BorrowedFrom = null          //   ... and the item it really belongs to
	},
	function create()
	{
		this.m.ID = "perk.bp_aug.two_weapon_fighter";
		this.m.Name = "双武器斗士";
		this.m.Description = "多年训练让你双手都能熟练作战。\n\n"
			+ "当主手已装备武器且副手空闲时，可在背包或仓库中右键点击任意单手近战武器，将其装备到副手。副手武器的技能也可与主手武器技能一同使用。\n\n"
			+ "双持两把近战武器时，每次近战攻击造成[color=" + ::Const.UI.Color.PositiveValue + "]+20%[/color]伤害（两只手均适用）。\n\n"
			+ "用[color=" + ::Const.UI.Color.PositiveValue + "]任意一只手[/color]的武器进行基础攻击后，有[color=" + ::Const.UI.Color.PositiveValue + "]20%[/color]概率立即用[color=" + ::Const.UI.Color.PositiveValue + "]另一只手[/color]的武器追加一次基础攻击。"
			+ "武器在哪只手无关紧要。追击消耗疲劳，但不消耗行动点。"
			+ "\n\n[color=" + ::Const.UI.Color.NegativeValue + "]触及距离[/color]仅由[color=" + ::Const.UI.Color.PositiveValue + "]主手（右手）[/color]武器决定，副手武器不会增加触及距离。"
			+ "\n\n[color=" + ::Const.UI.Color.NegativeValue + "]限制：[/color]"
			+ "\n - 副手栏必须为空，不能装备盾牌、投掷网、旗帜或手雷。"
			+ "\n - 弓、弩、投掷斧等远程武器不能装备在副手。"
			+ "\n - 双手近战武器只有拥有[color=" + ::Const.UI.Color.PositiveValue + "]巨大[/color]特性的佣兵才能放入副手。"
			+ "\n - 追击只会由基础武器攻击（挥砍、突刺、劈砍等）触发，斩首、还击等特殊攻击不会触发。"
			+ "\n - 双持两把武器时，双手握持加成不生效；上文的+20%伤害加成取代了双手握持加成。"
			+ "\n - 主手武器被移除时，副手武器会自动返回背包。"
			+ "\n\n[color=" + ::Const.UI.Color.PositiveValue + "]特性互动：[/color]"
			+ "\n - [color=" + ::Const.UI.Color.PositiveValue + "]巨大[/color]佣兵可双手各持一把双手近战武器（例如巨剑和战锤）。只要任一只手装备双手武器，双持架势的[color=" + ::Const.UI.Color.NegativeValue + "]+20%[/color]伤害便不再生效。"
			+ "\n - [color=" + ::Const.UI.Color.NegativeValue + "]矮小[/color]佣兵无论主手还是副手都不能使用双手武器。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_566.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_566_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	// ----- helpers ---------------------------------------------------------

	function isHugeActor()
	{
		local c = this.getContainer();
		if (c == null) return false;
		local a = c.getActor();
		if (a == null || ::MSU.isNull(a)) return false;
		return a.getSkills().hasSkill("trait.huge");
	}

	function isOffhandableWeapon( _item )
	{
		if (_item == null) return false;
		if (!::MSU.isKindOf(_item, "weapon")) return false;
		if (!_item.isItemType(::Const.Items.ItemType.Weapon)) return false;
		if (!_item.isItemType(::Const.Items.ItemType.MeleeWeapon)) return false;
		// Throwing weapons are flagged as RangedWeapon - exclude them.
		if (_item.isItemType(::Const.Items.ItemType.RangedWeapon)) return false;

		// BUG2 FIX: a masked 2H offhand (Huge dual-wield) has its TwoHanded bit
		// cleared by maskOffhand2H, so the isItemType checks below all miss it and
		// the follow-up / stance would never fire. The sentinel uniquely marks it.
		if (("bp_aug_huge_offhand_2h" in _item.m) && _item.m.bp_aug_huge_offhand_2h)
			return this.isHugeActor();

		// v1.5.27: Huge bros may wield a 2H weapon in their offhand.
		if (_item.isItemType(::Const.Items.ItemType.TwoHanded))
		{
			return this.isHugeActor();
		}
		if (!_item.isItemType(::Const.Items.ItemType.OneHanded)) return false;
		// 1H melee: 2H weapons also declare BlockedSlotType = Offhand.
		if (_item.getBlockedSlotType() == ::Const.ItemSlot.Offhand) return false;
		return true;
	}

	// First melee attack-skill of a given weapon (its "basic" attack: swing/thrust/split/...).
	function getBasicAttackSkill( _weapon )
	{
		if (_weapon == null) return null;
		local skills = _weapon.getSkills();
		if (skills == null || skills.len() == 0) return null;

		// Strategy 1: tagged IsWeaponSkill (vanilla convention)
		foreach (skill in skills)
		{
			if (skill == null) continue;
			if (!skill.isAttack() || skill.isRanged()) continue;
			if ("m" in skill && "IsWeaponSkill" in skill.m && skill.m.IsWeaponSkill)
			{
				return skill;
			}
		}

		// Strategy 2: positional fallback - first melee attack skill on the weapon
		foreach (skill in skills)
		{
			if (skill == null) continue;
			if (!skill.isAttack() || skill.isRanged()) continue;
			return skill;
		}

		return null;
	}

	// Tells if `_skill` is the actor's basic attack from the mainhand weapon
	// (or basic unarmed attack if no mainhand). Only those trigger our follow-up.
	function isMainhandBasicAttack( _skill, _actor )
	{
		if (_skill == null || !_skill.isAttack() || _skill.isRanged()) return false;

		local mainhand = _actor.getMainhandItem();
		if (mainhand != null)
		{
			local skillItem = _skill.getItem();
			local basic = this.getBasicAttackSkill(mainhand);
			if (basic == null || basic.getID() != _skill.getID()) return false;
			if (skillItem == null) return false;
			if (skillItem.getCurrentSlotType() == ::Const.ItemSlot.Mainhand) return true;
			// same-weapon dual-wield: the active twin still belongs to the offhand
			// (the mainhand swap has not happened yet) — it is still THE swing
			return skillItem.getCurrentSlotType() == ::Const.ItemSlot.Offhand && ::MSU.isNull(basic.getContainer());
		}

		// No mainhand: skill must come from the actor itself (no item attached).
		if (_skill.getItem() != null) return false;
		return ("m" in _skill) && ("IsWeaponSkill" in _skill.m) && _skill.m.IsWeaponSkill;
	}

	// Refresh the visual status effect: it's present whenever an offhand weapon is held.
	function refreshTwoWeaponEffect()
	{
		local container = this.getContainer();
		if (container == null) return;

		local actor = container.getActor();
		if (actor == null || actor.isNull()) return;

		local items = actor.getItems();
		if (items == null) return;

		local mainhand = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
		local offhand = items.getItemAtSlot(::Const.ItemSlot.Offhand);
		// Effect requires BOTH hands occupied: mainhand must exist too.
		// Without this check, removing the mainhand leaves the effect hanging
		// even though only the offhand weapon remains.
		local hasOffhandWeapon = mainhand != null && offhand != null && this.isOffhandableWeapon(offhand);
		local hasEffect = container.hasSkill(this.m.EffectID);

		if (hasOffhandWeapon && !hasEffect)
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_two_weapon_stance"));
		}
		else if (!hasOffhandWeapon && hasEffect)
		{
			container.removeByID(this.m.EffectID);
		}

		// BUG1: the offhand weapon's attacks are navelled onto the actor by the
		// equip path in mod_bp_augmenteds_rf.nut (onEquip is now called BEFORE
		// masking, so the engine binds them to the correct item instance and they
		// persist across skills.update()). Nothing to do here.
	}

	// ----- skill lifecycle -------------------------------------------------

	// ---- SAME-WEAPON DUAL-WIELD FIX (two weapons with the same attack IDs) ----
	// Vanilla skill_container.add() keeps the FIRST non-stacking skill with a
	// given ID and silently drops later ones. With two weapons of the same
	// kind (e.g. two two-handed hammers on a Huge bro) the attacks share IDs,
	// so only one hand's attack lives in the container — whichever was
	// equipped first. If it was the offhand's, every swing "came from the
	// left hand" and isMainhandBasicAttack() never accepted it; if it was the
	// mainhand's, the offhand follow-up skill had no container and the
	// follow-up bailed out. Either way the second strike never fired.
	// Fix:
	//   (a) the MAINHAND's attack always wins: the offhand duplicate is
	//       swapped out of the container for the mainhand's own skill;
	//   (b) the follow-up then BORROWS the mainhand skill object and points
	//       it at the offhand weapon for that one strike (offhand damage via
	//       onAnySkillUsed, offhand kill credit), restored right after.
	function ensureMainhandSkillsWin()
	{
		local c = this.getContainer();
		if (c == null || ::MSU.isNull(c)) return;
		local actor = c.getActor();
		if (actor == null || actor.isNull() || !actor.isAlive()) return;
		if (c.m.IsUpdating) { this.scheduleMainhandSkillsWin(); return; }
		if (this.m.FollowUpInProgress) return;   // a borrowed strike is resolving

		local items = actor.getItems();
		local mh = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
		local oh = items.getItemAtSlot(::Const.ItemSlot.Offhand);
		if (mh == null || mh == -1 || oh == null || oh == -1 || !this.isOffhandableWeapon(oh)) return;

		local mhSkills = mh.getSkills();
		if (mhSkills == null) return;
		foreach (idx, ms in mhSkills)
		{
			if (ms == null || !::MSU.isNull(ms.getContainer())) continue;   // already active
			local dup = null;
			foreach (sk in c.m.Skills)
				if (!sk.isGarbage() && sk.getID() == ms.getID()) { dup = sk; break; }
			if (dup == null) continue;
			local dupItem = dup.getItem();
			if (::MSU.isNull(dupItem) || dupItem != oh) continue;           // only offhand duplicates
			c.remove(dup);
			c.add(ms, idx + 1);
		}
	}

	function restoreBorrowed()
	{
		if (this.m.BorrowedSkill != null)
		{
			if (!::MSU.isNull(this.m.BorrowedSkill) && this.m.BorrowedFrom != null && !::MSU.isNull(this.m.BorrowedFrom))
				this.m.BorrowedSkill.setItem(this.m.BorrowedFrom);
			this.m.BorrowedSkill = null;
			this.m.BorrowedFrom = null;
		}
	}

	function onTurnEnd()
	{
		this.skill.onTurnEnd();
		this.restoreBorrowed();   // safety: never leave a skill pointed at the wrong hand
	}

	function onCombatFinished()
	{
		this.skill.onCombatFinished();
		this.restoreBorrowed();
	}

	function scheduleMainhandSkillsWin()
	{
		::Time.scheduleEvent(::TimeUnit.Real, 1, function( _self ) {
			if (!::MSU.isNull(_self) && !::MSU.isNull(_self.getContainer())) _self.ensureMainhandSkillsWin();
		}, this);
	}

	// The offhand weapon's twin of _skill (same ID), or null.
	function getOffhandTwin( _skill, _offhand )
	{
		if (_offhand == null || _offhand == -1) return null;
		foreach (s in _offhand.getSkills())
			if (s != null && s.getID() == _skill.getID()) return s;
		return null;
	}

	function onCombatStarted()
	{
		this.skill.onCombatStarted();
		this.scheduleMainhandSkillsWin();
	}

	function onAdded()
	{
		this.skill.onAdded();
		this.refreshTwoWeaponEffect();
		this.scheduleMainhandSkillsWin();
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container == null) return;
		local actor = container.getActor();
		if (actor == null || actor.isNull()) return;

		// If the actor still has a 1H melee in the offhand at the moment the
		// perk is removed, drop it back to the bag.
		// In the v1.5.8+ architecture, a perk-offhanded item has m.SlotType
		// already set to Offhand, so we just check isOffhandableWeapon() (which
		// looks at item-type flags, not slot type).
		local items = actor.getItems();
		if (items != null)
		{
			local offhand = items.getItemAtSlot(::Const.ItemSlot.Offhand);
			if (offhand != null && this.isOffhandableWeapon(offhand))
			{
				items.unequip(offhand);
				items.add(offhand);
			}
		}

		if (container.hasSkill(this.m.EffectID))
		{
			container.removeByID(this.m.EffectID);
		}
	}

	function onEquip( _item )
	{
		this.skill.onEquip(_item);
		this.refreshTwoWeaponEffect();
		this.scheduleMainhandSkillsWin();
	}

	// FIX BUG 3a: When the mainhand weapon is removed while an offhand weapon
	// is held, automatically return the offhand weapon to the bag. Fighting
	// dual-wield without a mainhand makes no sense and would leave a stranded
	// perk-offhanded weapon in the offhand slot.
	function onUnequip( _item )
	{
		this.skill.onUnequip(_item);

		local actor = this.getContainer().getActor();
		if (actor != null && !actor.isNull())
		{
			local items = actor.getItems();
			// After this unequip: if mainhand is now empty but offhand still
			// has our perk weapon, drop the offhand back to the bag.
			local mainhand = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
			local offhand  = items.getItemAtSlot(::Const.ItemSlot.Offhand);
			// Guard: skip if _item IS the offhand weapon. When we call
			// items.unequip(offhand) below, BB fires onUnequip(offhand) on all
			// skills before clearing the slot. Without this guard we'd see
			// mainhand=null + offhand=still-present and loop infinitely.
			if (mainhand == null && offhand != null && offhand != _item && this.isOffhandableWeapon(offhand))
			{
				items.unequip(offhand);
				if (items.hasEmptySlot(::Const.ItemSlot.Bag))
					items.addToBag(offhand);
				else
					items.add(offhand);
			}
		}

		this.refreshTwoWeaponEffect();
		this.scheduleMainhandSkillsWin();
	}

	// onUpdate: refresh the visual stance effect.
	//
	// NOTE: Reach correction is no longer done here. The hook on
	// weapon.onUpdateProperties in mod_bp_augmenteds_rf.nut skips the call
	// entirely for perk-offhanded weapons, so the offhand never adds its
	// properties (Reach, damage display, etc.) to _properties in the first place.
	// Subtracting here on top of that would produce mainhand_reach - offhand_reach,
	// which is wrong. The correct fix is simply not adding.
	function onUpdate( _properties )
	{
		this.skill.onUpdate(_properties);
		if (this.m.FollowUpInProgress) return;
		this.refreshTwoWeaponEffect();
	}

	// FIX BUG 3 (v1.5.12) — offhand swing tooltip / damage roll must use
	// the OFFHAND weapon's stats, not the mainhand's.
	//
	// Vanilla buildPropertiesForUse(skill, target) iterates every equipped
	// item's onUpdateProperties (which adds RegularDamage/etc. to _properties),
	// then every skill's onUpdate / onAnySkillUsed / onAfterUpdate.
	// Our weapon hook intentionally SKIPS onUpdateProperties for the
	// perk-offhanded item, so that offhand's stats don't leak into mainhand
	// attacks. The side effect is that when the OFFHAND swing calls
	// buildPropertiesForUse, _properties contains only mainhand stats —
	// so the offhand swing tooltip shows the mainhand weapon's damage range
	// (Bug 3) and the actual offhand damage roll uses the wrong values.
	//
	// Fix: when the skill being computed (`_skill`) belongs to the
	// perk-offhanded weapon, subtract the mainhand weapon's per-item
	// contributions and add the offhand weapon's contributions. After this
	// swap, _properties reflects the offhand weapon's stats — both for the
	// displayed Damage X-Y range and for the actual damage rolled when the
	// offhand follow-up fires.
	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (_skill == null) return;
		if (!_skill.isAttack() || _skill.isRanged()) return;

		local item = _skill.getItem();
		if (item == null) return;

		// "Perk-offhanded" indicator: currently in Offhand, and either a 1H
		// placement (declared Mainhand) or a masked 2H placement (Huge dual-wield,
		// identified by the sentinel since masking forced m.SlotType=Offhand).
		// BUG2 FIX.
		if (item.getCurrentSlotType() != ::Const.ItemSlot.Offhand)  return;
		local isMasked2H = ("bp_aug_huge_offhand_2h" in item.m) && item.m.bp_aug_huge_offhand_2h;
		if (item.getSlotType() != ::Const.ItemSlot.Mainhand && !isMasked2H) return;

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return;

		local mh = actor.getMainhandItem();
		if (mh == null) return;

		// Strip mainhand's per-item contribution (mirror of vanilla
		// weapon.onUpdateProperties + Reforged Reach hook).
		_properties.Stamina           -= mh.m.StaminaModifier;
		_properties.DamageRegularMin  -= mh.m.RegularDamage;
		_properties.DamageRegularMax  -= mh.m.RegularDamageMax;
		if (mh.m.ArmorDamageMult != 0)
		{
			_properties.DamageArmorMult /= mh.m.ArmorDamageMult;
		}
		_properties.DamageDirectAdd   -= mh.m.DirectDamageAdd;
		_properties.HitChance[::Const.BodyPart.Head] -= mh.m.ChanceToHitHead;
		if (("Reach" in _properties) && ("Reach" in mh.m) && !actor.isDisarmed())
		{
			_properties.Reach -= mh.m.Reach;
		}

		// Apply offhand weapon's contribution in its place.
		_properties.Stamina           += item.m.StaminaModifier;
		_properties.DamageRegularMin  += item.m.RegularDamage;
		_properties.DamageRegularMax  += item.m.RegularDamageMax;
		_properties.DamageArmorMult   *= item.m.ArmorDamageMult;
		_properties.DamageDirectAdd   += item.m.DirectDamageAdd;
		_properties.HitChance[::Const.BodyPart.Head] += item.m.ChanceToHitHead;
		if (("Reach" in _properties) && ("Reach" in item.m) && !actor.isDisarmed())
		{
			_properties.Reach += item.m.Reach;
		}
	}

	// ---------------------------------------------------------------------

	// ----- the follow-up attack itself -------------------------------------
	// This event is added to the skill class by Reforged's experimental_modules
	// (onAnySkillExecutedFully.nut). It fires after a skill use is fully resolved.

	// SYMMETRIC follow-up: which hand's BASIC attack was _skill?
	// "Mainhand" / "Offhand" / null. The follow-up then comes from the OTHER
	// hand — so it no longer matters which hand a weapon ended up in after
	// swaps, battles and re-equips (Augmenteds assigns hands by equip order).
	function getStrikingHand( _skill, _actor )
	{
		if (this.isMainhandBasicAttack(_skill, _actor)) return "Mainhand";
		if (_skill == null || !_skill.isAttack() || _skill.isRanged()) return null;
		local item = _skill.getItem();
		if (item == null || ::MSU.isNull(item) || item.getCurrentSlotType() != ::Const.ItemSlot.Offhand) return null;
		if (!this.isOffhandableWeapon(item) || _actor.getMainhandItem() == null) return null;
		local basic = this.getBasicAttackSkill(item);
		return (basic != null && basic.getID() == _skill.getID()) ? "Offhand" : null;
	}

	function onAnySkillExecutedFully( _skill, _targetTile, _targetEntity, _forFree )
	{
		// Don't chain off ourselves.
		if (this.m.FollowUpInProgress)
		{
			this.m.FollowUpInProgress = false;

			// The offhand follow-up has now fully resolved — its kill (if any)
			// already fired Legacy's onKill while the tag below was live. This
			// is the correct, async-safe point to drop the dual-wield tag: it
			// is set just before useForFree and released here, so it survives
			// the frames Reforged takes to apply the hit. No-op without Legacy.
			local twfActor = this.getContainer().getActor();
			if (twfActor != null && ("m" in twfActor) && ("bp_aug_wk_offhand" in twfActor.m))
				delete twfActor.m.bp_aug_wk_offhand;

			this.restoreBorrowed();
			return;
		}
		if (_forFree) return;

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull() || !actor.isAlive()) return;
		if (!::Tactical.TurnSequenceBar.isActiveEntity(actor)) return;

		if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive()) return;

		local hand = this.getStrikingHand(_skill, actor);
		if (hand == null)
		{
			return;
		}

		// Decide which skill to follow up with and at what chance.
		local mainhand = actor.getMainhandItem();
		local offhand = actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);

		local hasFlorentine = this.getContainer().hasSkill("perk.bp_aug.florentine_stance");

		local followUpSkill = null;
		local chance = 0;

		// Two-Weapon Fighter only handles the dual-wield case. The unarmed
		// brawler follow-up was moved to Monastery Training in 1.5.14, and
		// Monastery Training itself yields to TWF if the actor has both
		// perks -- so the two never fire on the same swing.
		// Chances: 20% baseline (1.5.15: was 15%), 25% with Florentine Stance.
		if (offhand != null && this.isOffhandableWeapon(offhand) && mainhand != null)
		{
			// the OTHER hand follows up
			followUpSkill = this.getBasicAttackSkill(hand == "Offhand" ? mainhand : offhand);
			chance = hasFlorentine ? 25 : 20;
		}
		else
		{
			return;
		}

		if (followUpSkill == null)
		{
			return;
		}

		// Same-weapon dual-wield: the offhand's attack is shadowed (no
		// container). Borrow the active twin (the mainhand's skill object) and
		// point it at the offhand weapon for this one strike.
		local borrowed = null, borrowedFrom = null;
		if (hand == "Mainhand" && ::MSU.isNull(followUpSkill.getContainer()))
		{
			local twin = null;
			foreach (sk in this.getContainer().m.Skills)
				if (!sk.isGarbage() && sk.getID() == followUpSkill.getID()) { twin = sk; break; }
			if (twin == null) return;
			borrowed = twin;
			borrowedFrom = twin.getItem();
			followUpSkill = twin;
		}

		local roll = chance < 100 ? ::Math.rand(1, 100) : 100;
		local visible = !actor.isHiddenToPlayer() && _targetTile.IsVisibleForPlayer;

		// FIX BUG 1: Log BOTH successful and failed follow-up rolls so the
		// player can see that the mechanic is running and what the chance was.
		if (roll > chance)
		{
			if (visible)
			{
				::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
					+ " — 副手追击未触发[双持战士，判定结果 "
					+ roll + "/" + chance + "]");
			}
			return;
		}

		this.getContainer().setBusy(true);

		local self = this;
		local tag = {
			Self = self,
			Actor = actor,
			Skill = followUpSkill,
			Offhand = hand == "Mainhand" ? offhand : null,   // Legacy dual-wield credit (only when the OFFHAND follows up)
			TargetEntity = _targetEntity,
			TargetTile = _targetTile,
			Container = this.getContainer(),
			Chance = chance,
			Roll = roll,
			Visible = visible,
			Borrowed = borrowed,          // same-weapon dual-wield, see above
			BorrowedFrom = borrowedFrom
		};

		::Time.scheduleEvent(::TimeUnit.Virtual,
			!actor.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer ? 450 : 1,
			function( _t ) {
				if (::MSU.isNull(_t.Actor) || !_t.Actor.isAlive() || _t.Actor.isDying()
				    || ::MSU.isNull(_t.TargetEntity) || !_t.TargetEntity.isAlive() || _t.TargetEntity.isDying()
				    || ::MSU.isNull(_t.Skill) || _t.Skill.isGarbage() || ::MSU.isNull(_t.Skill.getContainer()))
				{
					if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
					return;
				}
				// Not while the blow before still knocks him away: a man killed in flight takes the whole game down.
				if (_t.Skill.RF_isExecuting() || ::Tactical.getNavigator().isTravelling(_t.TargetEntity) || ::Tactical.getNavigator().isTravelling(_t.Actor))
				{
					local waits = ("Waits" in _t) ? _t.Waits + 1 : 1;
					_t.Waits <- waits;
					if (waits > 600)
					{
						if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
						return;
					}
					::Time.scheduleEvent(::TimeUnit.Virtual, 1, ::callee(), _t);
					return;
				}
				if (!_t.Actor.isPlacedOnMap() || !_t.TargetEntity.isPlacedOnMap() || _t.TargetTile == null
				    || _t.TargetEntity.getTile().ID != _t.TargetTile.ID)
				{
					if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
					return;
				}
				local usable = false;
				if (_t.Borrowed != null)
				{
					if (_t.Offhand != null && !::MSU.isNull(_t.Offhand) && _t.Offhand.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
					{
						_t.Borrowed.setItem(_t.Offhand);
						usable = _t.Skill.isUsable() && _t.Skill.verifyTargetAndRange(_t.TargetTile, _t.Actor.getTile());
						if (_t.BorrowedFrom != null && !::MSU.isNull(_t.BorrowedFrom))
							_t.Borrowed.setItem(_t.BorrowedFrom);
					}
				}
				else
				{
					usable = _t.Skill.isUsable() && _t.Skill.verifyTargetAndRange(_t.TargetTile, _t.Actor.getTile());
				}
				if (!usable)
				{
					if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
					return;
				}

				// FIX BUG 1: Log the successful follow-up, showing the roll
				// and the chance so the player can see both hits in the log.
				if (_t.Visible)
				{
					::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_t.Actor)
						+ "再次使用副手武器攻击：" + _t.Skill.getName()
						+ " [双持战士，判定结果 " + _t.Roll + "/" + _t.Chance + "]");
				}

				_t.Self.m.FollowUpInProgress = true;
				::Const.SkillCounter++;
				if (_t.Borrowed != null)
				{
					_t.Borrowed.setItem(_t.Offhand);      // this strike is the offhand's
					_t.Self.m.BorrowedSkill = _t.Borrowed;
					_t.Self.m.BorrowedFrom = _t.BorrowedFrom;
				}

				// Manual fatigue deduction: useForFree() bypasses both AP
				// and Fatigue costs. The perk description promises an
				// AP-free strike that still costs fatigue, so we apply
				// the fatigue manually before firing the follow-up.
				// Pattern: Reforged perk_rf_rebuke:134.
				_t.Actor.setFatigue(::Math.min(
					_t.Actor.getFatigueMax(),
					_t.Actor.getFatigue() + _t.Skill.getFatigueCost()
				));

				// --- Legacy (Item History Tracker) dual-wield credit ---
				// Tag the actor with the offhand weapon we are about to strike
				// with, so Legacy's onKill attributes the kill to the OFFHAND,
				// not the mainhand.
				//
				// Reforged executes skills ASYNCHRONOUSLY: useForFree() only
				// STARTS the strike and returns immediately; the hit, the death
				// and Legacy's onKill all land several frames LATER. So the tag
				// must OUTLIVE this call — deleting it right after useForFree
				// (as earlier builds did) removed it before the kill resolved,
				// which is exactly why offhand kills kept crediting the mainhand.
				//
				// The tag is instead cleared in onAnySkillExecutedFully, in the
				// FollowUpInProgress branch, which by definition fires only once
				// the strike has fully resolved (after the kill). Its lifetime
				// is therefore tied to FollowUpInProgress, set just above.
				// No-op if Legacy isn't loaded (nothing ever reads the field).
				if (("m" in _t.Actor) && _t.Offhand != null)
					_t.Actor.m.bp_aug_wk_offhand <- _t.Offhand;

				try {
					_t.Skill.useForFree(_t.TargetTile);
				} catch (eUse) {
					_t.Self.restoreBorrowed();
					::logWarning("BP_Aug two-weapon follow-up: useForFree error [" + eUse + "]");
					// The strike threw, so its onAnySkillExecutedFully will not
					// fire — perform the cleanup that branch normally does, here:
					// drop the tag and release the FollowUpInProgress guard so
					// the next genuine attack's follow-up isn't swallowed.
					if (("m" in _t.Actor) && ("bp_aug_wk_offhand" in _t.Actor.m))
						delete _t.Actor.m.bp_aug_wk_offhand;
					if (("m" in _t.Self) && ("FollowUpInProgress" in _t.Self.m))
						_t.Self.m.FollowUpInProgress = false;
				}

				_t.Container.setBusy(false);
			},
			tag);
	}
});
