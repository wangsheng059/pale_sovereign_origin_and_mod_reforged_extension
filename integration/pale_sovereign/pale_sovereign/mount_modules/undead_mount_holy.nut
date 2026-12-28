// 亡灵坐骑畏圣：祝圣武器和圣教军打在亡灵坐骑身上，坐骑那一份伤害 +25%，不看骑手是死是活，也不看武器握在谁手里。
// 骑手本身算亡灵时，圣教军的加成在分摊之前已经乘过，这里不再重复乘。敌我双方一致。
local S = ::PaleSovereign, M = S.Mounts;

M.HolyMountMult <- 1.25;   // 同 racial.pale_crusader_bane_undead

M.getHolyMountMult <- function( _actor, _state, _skill, _hitInfo )
{
    if (!_state.Mount.Undead && _state.Rider != "spectral" || _skill == null || !_skill.isAttack())
        return 1.0;
    // 冲撞、践踏这类固定伤害不算武器命中
    if ("PaleMountFixed" in _hitInfo || !("MV_PropertiesForUse" in _hitInfo) || _hitInfo.MV_PropertiesForUse == null)
        return 1.0;
    local container = _skill.getContainer();
    if (container == null || ::MSU.isNull(container))
        return 1.0;
    local attacker = container.getActor(), weapon = this.describeAttack(_skill, attacker).Weapon;
    local counted = S.isUndeadTarget(_actor), blessed = weapon != null && S.isConsecratedItem(weapon);
    local bane = attacker.getSkills().hasSkill("racial.pale_crusader_bane_undead");
    local mult = (bane ? !counted : blessed) ? this.HolyMountMult : 1.0;
    if (counted)
        return mult;
    // 活人骑着亡灵坐骑：光环与祝圣骑枪冲锋的对亡灵加成也只算在坐骑头上
    local aura = attacker.getSkills().getSkillByID("effects.pale_crusader_aura_receiver");
    if (aura != null && aura.m.ActiveTier > 0 && !aura.isAltarLost())
        mult *= aura.m.ActiveTier == 4 ? 1.15 : 1.10;
    local charge = this.Battle != null ? this.Battle.Charge : null;
    if (blessed && this.isLance(weapon) && charge != null && charge.Phase == "weapon" && ::MSU.isEqual(charge.Rider, attacker))
        mult *= 1.15;
    return mult;
};

foreach (id, def in M.Mounts)
    if (def.Undead)
        def.TraitText.push("畏圣：祝圣武器与圣教军对坐骑造成的伤害 +" + ::Math.round((M.HolyMountMult - 1.0) * 100) + "%");
