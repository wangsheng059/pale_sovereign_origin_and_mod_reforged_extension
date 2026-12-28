local S=::PaleSovereign;
S.Species <- {
    wyvern_scales=["飞龙鳞甲","免疫中毒和缴械。受到的远程伤害 −15%，攻击中毒目标时伤害 +10%。"],
    flamewing_boss=["熔焰龙鳞","免疫火焰、中毒和定身。受到的远程伤害 −20%。回合开始时，相邻且不免疫火焰的敌人受到 6 点灼烧伤害。"],
    gryphon_apex=["裂空猛禽","俯冲猛扑或攻击生命值高于 75% 的目标时，对护甲伤害 +15%，命中头部概率 +10%。"],
    eagle_eyes=["锐目鹰爪","攻击带有巨鹰标记的目标时命中 +10，伤害 +10%。"],
    frost_eagle=["极北寒羽","攻击带有巨鹰标记的目标时命中 +10，伤害 +10%。免疫雪地移动惩罚，猛啄命中使目标主动值 −15，持续 1 回合。"],
    vulture_carrion=["食腐耐灼","免疫火焰地格与持续灼烧。攻击流血或生命值低于 50% 的目标时伤害 +10%。"],
    gargoyle_stone=["黑曜岩躯","免疫流血、中毒、伤势与夜战惩罚。受到的穿刺或远程伤害 −25%，两者不叠加。"],
    vampiric_bat=["夜翼血裔","免疫夜战惩罚。夜间主动值 +15，每回合滞空消耗减少 3 点疲劳。"],
    frost_raven=["墓霜鸦羽","免疫雪地移动惩罚。攻击受到墓森骨寒影响的目标时命中 +10。"],
    barrow_crows=["散影鸦群","受到的远程伤害 −30%，免疫击退和定身。"]
};
S.hasVenom <- function(a)
{
    if(a==null || ::MSU.isNull(a)) return false;
    foreach(id in ["effects.goblin_poison","effects.poisoned","effects.spider_poison","effects.pale_goblin_court_poison","effects.pale_giant_spider_poison","effects.pale_wyvern_poison","effects.pale_wyvern_bone_poison","effects.pale_wyvern_thorns_poison","effects.pale_corpse_poison"])
        if(a.getSkills().hasSkill(id)) return true;
    return false;
};
S.applySpecies <- function(a,key,perks)
{
    local list=a.getSkills();
    if(key!="")
    {
        local s=::new("scripts/skills/racial/pale_species");
        s.configure(key);
        if(!list.hasSkill(s.getID())) list.add(s);

    }
    foreach(name in perks)
    {
        local s=::new("scripts/skills/perks/perk_"+name);
        if(!list.hasSkill(s.getID())) list.add(s);
    }
};

S.BriefEffects <- {
    flamewing_phase2=["折翼狂暴","无法再飞行或喷火。行动点数上限 10，近战伤害 +20%，免疫击退与抓取。",0],
    frost_peck=["寒羽侵骨","主动值 −15。",1],
    fh_marshal_rally=["纹章督阵","近战防御 +6。",1],
    fh_vizier_decree=["镀金号令","主动值 +20，近战技能 +6。",2],
    fh_king_bane=["毒巢君主","中毒的敌人对你造成的伤害 −15%。",0],
    fh_aerie_dive=["天翼破阵","俯冲冲锋命中时，目标进行难度 −10 的士气检定并踉跄 1 回合。",0],
    fh_eagle_snipe=["金鹰猎杀","射击带有巨鹰标记的目标时伤害 +15%，穿甲伤害比例 +10%。",0]
};
S.applyBriefEffect <- function(a,key)
{
    local list=a.getSkills(), id="effects.pale_"+key, e=list.getSkillByID(id);
    if(e!=null) {e.m.Turns=this.BriefEffects[key][2];return;}
    e=::new("scripts/skills/effects/pale_balance_effect");
    e.configure(key);
    list.add(e);
};

// Snow is a subtype. Normalize only the ground step on snow, preserving air and elevation costs.
S.snowMovement <- function(a,tile,level,undo)
{
    local ts=::Const.Tactical.TerrainSubtype, tt=::Const.Tactical.TerrainType;
    local move=undo?a.actor.onMovementUndo:a.actor.onMovementStep;
    if((tile.Subtype!=ts.Snow && tile.Subtype!=ts.LightSnow) || this.Flight.isAirborne(a) ||
       tile.Type==tt.Impassable || tile.Type==tt.DeepWater || tile.Type==tt.FlatGround)
        return move.call(a,tile,level);
    local ap=a.m.ActionPointCosts, fat=a.m.FatigueCosts, result;
    a.m.ActionPointCosts=clone ap;
    a.m.FatigueCosts=clone fat;
    a.m.ActionPointCosts[tile.Type]=ap[tt.FlatGround];
    a.m.FatigueCosts[tile.Type]=fat[tt.FlatGround];
    try {result=move.call(a,tile,level);}
    catch(e) {a.m.ActionPointCosts=ap; a.m.FatigueCosts=fat; throw e;}
    a.m.ActionPointCosts=ap;
    a.m.FatigueCosts=fat;
    return result;
};
