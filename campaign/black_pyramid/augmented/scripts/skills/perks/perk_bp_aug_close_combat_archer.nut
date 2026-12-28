// This perk has two effects:
//
//  1) Marker for the mods_hookExactClass overrides in mod_bp_augmenteds_rf.nut
//     that bypass the Zone-of-Control block on quick_shot / aimed_shot when the
//     mainhand is a Bow.
//
//  2) Concentration penalty: while standing in a real ZoC threat (any adjacent
//     enemy with a melee weapon that isn't stunned/fleeing/rooted/etc — the
//     engine's own ZoC test already excludes those), apply -10 Ranged Skill.
//     The archer can keep shooting, but his aim slips while dodging blows.
//     hasZoneOfControlOtherThan is the same primitive vanilla actor logic uses
//     for "is this tile under threat" — no need to reimplement the exclusion
//     rules for crowd-control effects.

this.perk_bp_aug_close_combat_archer <- this.inherit("scripts/skills/skill", {
	m = {
		BowShots = [ "actives.quick_shot", "actives.aimed_shot", "actives.rf_flaming_arrows" ]
	},
	function create()
	{
		this.m.ID = "perk.bp_aug.close_combat_archer";
		this.m.Name = "近战弓手";
		this.m.Description = "作为一名技艺娴熟的弓手，即使陷入近身混战，你也能闪避攻击并用弓反击。\n\n[color="
			+ ::Const.UI.Color.PositiveValue + "]弓[/color]在陷入近战时仍可使用，但不适用于弩。\n\n当手持近战武器的敌人相邻并对你构成威胁时，你的瞄准会受到影响：[color="
			+ ::Const.UI.Color.NegativeValue + "]远程技能 −10[/color]，直到威胁解除（敌人被击晕、逃跑或以其他方式无法攻击时也会解除）。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_564.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_564_sw.png";
		this.m.IconMini = "perk_bp_close_combat_archer_mini";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	// Hardened blocks these shots while engaged in melee with its own switch
	// (m.HD_UsableWhileEngagedInMelee = false, checked in every skill's isUsable),
	// which the isUsable bypass in mod_bp_augmenteds_rf cannot get past. So the
	// perk turns that switch on for its bow shots while a bow is in hand, and back
	// off otherwise. Without Hardened the field does not exist and nothing happens.
	function onAfterUpdate( _properties )
	{
		local container = this.getContainer();
		if (container == null) return;
		local actor = container.getActor();
		if (actor == null || ::MSU.isNull(actor)) return;
		local weapon = actor.getMainhandItem();
		local bow = weapon != null && weapon.isWeaponType(::Const.Items.WeaponType.Bow);
		foreach (id in this.m.BowShots)
		{
			local s = container.getSkillByID(id);
			if (s == null) continue;
			try { s.m.HD_UsableWhileEngagedInMelee = bow; } catch (e) {}
		}
	}

	function onRemoved()
	{
		local container = this.getContainer();
		if (container == null) return;
		foreach (id in this.m.BowShots)
		{
			local s = container.getSkillByID(id);
			if (s == null) continue;
			try { s.m.HD_UsableWhileEngagedInMelee = false; } catch (e) {}
		}
	}

	function onUpdate( _properties )
	{
		if (!::Tactical.isActive()) return;

		local container = this.getContainer();
		if (container == null) return;
		local actor = container.getActor();
		if (actor == null || ::MSU.isNull(actor)) return;

		// Only matters when the bro is actually holding a bow — that's the
		// kit this perk applies to (crossbows / throws are unaffected by
		// the rest of the perk too, so the concentration penalty stays
		// consistent with the perk's enabling clause).
		local weapon = actor.getMainhandItem();
		if (weapon == null) return;
		if (!weapon.isWeaponType(::Const.Items.WeaponType.Bow)) return;

		// During battle teardown (flee -> onBattleEnded -> worsenMood
		// recomputes every bro's skills via skill_container.update), entities
		// are already removed from the map, yet ::Tactical.isActive() still
		// reports true and getTile() still returns a stale tile. The native
		// hasZoneOfControlOtherThan then walks the tile's ZoC list and
		// dereferences destroyed adjacent entities -> hard C++ crash. Bail out
		// the moment this actor is no longer placed on the map (RF uses the
		// same isPlacedOnMap guard around its own ZoC/Reach logic).
		if (!actor.isPlacedOnMap()) return;

		local tile = actor.getTile();
		if (tile == null) return;

		// Confirm the tile still belongs to this actor. If teardown already
		// reassigned/cleared it, skip rather than query stale ZoC data.
		if (tile.getEntity() != actor) return;

		// hasZoneOfControlOtherThan returns true ONLY for adjacent enemies
		// with active ZoC — meaning they have a melee weapon AND aren't
		// stunned, fleeing, rooted, etc. (BB strips ZoC on those effects).
		// So this is exactly the condition the user described.
		if (tile.hasZoneOfControlOtherThan(actor.getAlliedFactions()))
		{
			_properties.RangedSkill -= 10;
		}
	}
});
