// Vanguard Holy Seal (先锋圣印) bestowed by T4 High Priest / Boss Cardinal.
this.pale_crusader_seal_vanguard_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Granter = null,
        FirstStunBlocked = false
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_seal_vanguard";
        this.m.Name = "先锋圣印";
        this.m.Description = "受大审判官亲授先锋圣印：近战防御 +8、免疫击退与抓取、抵消首次眩晕、造成总伤害 +10%（授印者阵亡后下回合消散）。";
        this.m.Icon = "skills/pale_crusader_aura_t4.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function setGranter( _actor )
    {
        this.m.Granter = ::MSU.asWeakTableRef(_actor);
    }

    function onUpdate( _properties )
    {
        _properties.MeleeDefense += 8;
        _properties.IsImmuneToKnockBackAndGrab = true;
        _properties.DamageTotalMult *= 1.10;
        if (!this.m.FirstStunBlocked)
            _properties.IsImmuneToStun = true;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        // If hit by a stun-capable mace/club skill while stun block was active, consume the one-time stun ward.
        if (!this.m.FirstStunBlocked && _attacker != null && !::MSU.isNull(_attacker))
        {
            local mh = _attacker.getMainhandItem();
            if (mh != null && mh.isWeaponType(::Const.Items.WeaponType.Mace))
                this.m.FirstStunBlocked = true;
        }
    }

    function onTurnStart()
    {
        if (this.m.Granter == null || ::MSU.isNull(this.m.Granter) || !this.m.Granter.isAlive() || this.m.Granter.isDying())
            this.removeSelf();
    }
});
