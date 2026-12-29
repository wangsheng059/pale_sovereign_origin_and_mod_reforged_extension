local S = ::PaleSovereign, M = S.Mounts;

M.HolyMountMult <- 1.0;

M.getHolyMountMult <- function( _actor, _state, _skill, _hitInfo )
{
    if (_skill == null || !_skill.isAttack())
        return 1.0;
    // 冲撞、践踏这类固定伤害不算武器命中
    if ("PaleMountFixed" in _hitInfo || !("MV_PropertiesForUse" in _hitInfo) || _hitInfo.MV_PropertiesForUse == null)
        return 1.0;
    local container = _skill.getContainer();
    if (container == null || ::MSU.isNull(container))
        return 1.0;
    local attacker = container.getActor(), weapon = this.describeAttack(_skill, attacker).Weapon;
    local counted = S.isUndeadTarget(_actor), blessed = weapon != null && S.isConsecratedItem(weapon);
    local mult = 1.0;
    local undead=_state.Mount.Undead || _state.Rider=="spectral";
    if (counted==undead) return mult;
    // 活人骑着亡灵坐骑：光环与祝圣骑枪冲锋的对亡灵加成也只算在坐骑头上
    local aura = attacker.getSkills().getSkillByID("effects.pale_crusader_aura_receiver");
    if (aura != null && aura.m.ActiveTier > 0 && !aura.isAltarLost())
        mult *= aura.m.ActiveTier == 4 ? 1.08 : 1.05;
    local charge = this.Battle != null ? this.Battle.Charge : null;
    if (_skill.getID()=="actives.pale_lance_thrust" && blessed && this.isLance(weapon) && charge != null && charge.Phase == "weapon" && ::MSU.isEqual(charge.Rider, attacker))
        mult *= 1.15;
    return counted ? 1.0/mult : mult;
};
