// ============================================================
//  bp_ring_crushing_effect.nut  →  scripts/skills/effects/
//
//  Hidden effect: "Crushing Blow" (StatID 18 of the BP_jewelry ring).
//  Every weapon attack rolls a fixed chance (5%). On success the hit
//  gets extra damage equal to 10% of the target's CURRENT hitpoints,
//  added as WEAPON damage: it goes through the attack's own armor /
//  regular multipliers, armor and damage reduction like a normal hit.
//  Only for this one hit. A miss wastes the proc — nothing carries over.
//
//  Roll points (one roll per attack attempt on a target):
//    • hit  → onBeforeTargetHit (damage is added to hitInfo)
//    • miss → onTargetMissed    (only logged, the proc is lost)
//
//  NON-STACKING: any skill carrying the field BP_CrushingBlowChance
//  counts as a Crushing Blow source (ring now, maybe a weapon later).
//  Only ONE source acts per attack: the one with the highest chance
//  (first in the skill list on a tie).
//
//  Log lines mirror Two-Weapon Fighter: "[Crushing Blow, rolled X/Y]".
//  STATELESS, nothing is serialised. Added/removed by bp_ring.nut.
// ============================================================

this.bp_ring_crushing_effect <- this.inherit("scripts/skills/skill", {
    m = {},

    // Source marker + chance (%). Fixed for the ring.
    BP_CrushingBlowChance = 5,
    BP_CrushingBlowHPPct  = 10,

    function create()
    {
        this.m.ID                   = "effects.bp_ring_crushing";
        this.m.Name                 = "戒指：粉碎重击";
        this.m.Icon                 = "";
        this.m.IconMini             = "";
        this.m.Overlay              = "";
        this.m.Type                 = this.Const.SkillType.StatusEffect;
        this.m.Order                = this.Const.SkillOrder.Perk;
        this.m.IsActive             = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsStacking           = false;
        this.m.IsHidden             = true;
    }

    // Is this the one Crushing Blow source that acts? (non-stacking)
    function BP_isActiveCrushingSource()
    {
        local best = null;
        foreach (sk in this.getContainer().m.Skills)
        {
            if (sk.isGarbage() || !("BP_CrushingBlowChance" in sk)) continue;
            if (best == null || sk.BP_CrushingBlowChance > best.BP_CrushingBlowChance) best = sk;
        }
        return best == this;
    }

    function BP_isEligibleSkill( _skill )
    {
        return _skill != null && _skill.isAttack() && _skill.m.IsWeaponSkill;
    }

    function BP_canLog( _actor, _target )
    {
        if (_actor.isHiddenToPlayer()) return false;
        if (_target == null || !_target.isPlacedOnMap()) return true;
        return _target.getTile().IsVisibleForPlayer;
    }

    function BP_roll()
    {
        return ::Math.rand(1, 100);
    }

    function onBeforeTargetHit( _skill, _targetEntity, _hitInfo )
    {
        if (!this.BP_isEligibleSkill(_skill) || _targetEntity == null) return;
        if (!this.BP_isActiveCrushingSource()) return;

        local actor  = this.getContainer().getActor();
        local chance = this.BP_CrushingBlowChance;
        local roll   = this.BP_roll();
        local doLog  = this.BP_canLog(actor, _targetEntity);

        if (roll > chance)
        {
            if (doLog)
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
                    + " —— 粉碎重击未触发【判定 " + roll + "/" + chance + "】");
            return;
        }

        // Extra BASE weapon damage = 10% of the target's current HP,
        // run through the same multipliers MV uses for the weapon roll.
        local bonus = ::Math.max(1, ::Math.round(_targetEntity.getHitpoints() * this.BP_CrushingBlowHPPct / 100.0));

        local p = ("MV_PropertiesForUse" in _hitInfo) ? _hitInfo.MV_PropertiesForUse : null;
        local regMult = 1.0, armMult = 1.0, totMult = 1.0;
        if (p != null)
        {
            regMult = p.DamageRegularMult;
            armMult = p.DamageArmorMult;
            totMult = p.DamageTotalMult * (_skill.isRanged() ? p.RangedDamageMult : p.MeleeDamageMult);
        }

        _hitInfo.DamageRegular += bonus * regMult * totMult;
        _hitInfo.DamageArmor   += bonus * armMult * totMult;

        if (doLog)
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
                + " 对" + ::Const.UI.getColorizedEntityName(_targetEntity) + "打出粉碎重击"
                + "：武器伤害+" + bonus + "（相当于其生命值的" + this.BP_CrushingBlowHPPct + "%）"
                + "【粉碎重击，判定 " + roll + "/" + chance + "】");
    }

    function onTargetMissed( _skill, _targetEntity )
    {
        if (!this.BP_isEligibleSkill(_skill)) return;
        if (!this.BP_isActiveCrushingSource()) return;

        local actor  = this.getContainer().getActor();
        local chance = this.BP_CrushingBlowChance;
        local roll   = this.BP_roll();
        if (!this.BP_canLog(actor, _targetEntity)) return;

        if (roll > chance)
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
                + " —— 粉碎重击未触发【判定 " + roll + "/" + chance + "】");
        else
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
                + " —— 粉碎重击已触发，但攻击落空，效果作废"
                + "【判定 " + roll + "/" + chance + "】");
    }
});
