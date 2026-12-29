// Mammoths use the normal mounted record, movement and attack lifecycle.
local S=::PaleSovereign,M=S.Mounts,V=M.Visuals;
M.registerFamily("mammoth",{
    Name="猛犸",Reach=2,Share=35,Initiative=-20,Light="never",LimitWeight=false,ImmuneToPull=true,
    RangedDefense=-5,MountFatMax=104,MountFatRec=12,SizeClass=9,Remains=6,StartlesHorses=true,
    Charge={AP=5,Fatigue=28,Max=3,Turn="none",Ram=[0,0,10,18,26],ArmorDamageMult=1.40,IgnorePushback=true,Push=3}
});
M.MammothIDs <- ["tundra_mammoth","war_mammoth","undead_mammoth","dread_war_mammoth"];
foreach (row in [
    ["tundra_mammoth","冻原猛犸",3,false,165,104,12,5800],["war_mammoth","战争猛犸",4,false,230,118,13,9500],
    ["undead_mammoth","骸骨猛犸",3,true,138,114,13,5800],["dread_war_mammoth","冥骸战象",4,true,192,128,14,9500]])
{
    local high=row[2]==4;
    M.registerMount(row[0],{
        Name=row[1],Family="mammoth",Tier=row[2],Undead=row[3],Durability=row[4],BaseMountFatigue=row[5],BaseMountRecovery=row[6],Value=row[7],
        Share=high?40:35,Initiative=high?-25:-20,SizeClass=high?11:9,SkeletalPiercingResist=row[3],
        Icon=row[3]?"mounts/pale_mount_ironmane_rotten_boar_70x70.png":"mounts/pale_mount_ironmane_boar_70x70.png",
        Description=row[3]?"霜土之下的巨骨由魂火重新牵引。":"冻河与长夜养出的巨兽。它的长牙足以撞开盾阵。",
        TraitText=["无负重上限，骑手负重按四分之一折算。远程防御 −5。","允许雪原直线冲锋，能以巨牙横扫前方三格。","冰霜抗性 +40%，火焰抗性 "+(row[3]?"−50%，圣光抗性 −25%。":"−25%。")]
    });
}
M.Content.BoneBindMap.tundra_mammoth <- "undead_mammoth";
M.Content.BoneBindMap.war_mammoth <- "dread_war_mammoth";
foreach (r in [
    ["mammoth_hide_war_harness","冻原兽皮战鞍","mammoth",95,8,"medium",false,2350,"在雪原上发起冲锋时，坐骑疲劳消耗降低 20%。"],
    ["mammoth_iron_spiked_barding","铁棘战象铠","mammoth",165,14,"heavy",false,3750,"冲撞伤害 +15%，命中额外削减 20 点身甲。"],
    ["nether_bone_mammoth_barding","冥骸战象骨铠","mammoth",185,14,"heavy",true,4000,"免疫流血，近战命中坐骑者承受 8–12 点死灵反震。"],
    ["bone_spike_boar_saddle","骨刺轻猪鞍","boar",55,4,"light",false,1160,"这种轻鞍用骨刺保护战猪的胸腹。"],
    ["blackstone_imperial_barding","黑石帝陵重马铠","horse",175,14,"heavy",true,4050,"古帝近卫重铠，保护亡灵战马。"]])
{
    M.registerArmor(r[0],{Name=r[1],Families=[r[2]],Class=r[5],Armor=r[3],MountFatPenalty=r[4],UndeadOnly=r[6],
        BoneRepair=r[6],MinTier=r[2]=="mammoth"?3:1,ChargeFatigue=0,ChargeRange=0,Initiative=0,Value=r[7],
        Icon="mounts/armor/pale_marmor_"+r[0]+".png",Description=r[8],TraitText=[r[8]]});
}
// Use complete, existing ride layers during phase one. No new tactical bodies or rider composites.
V.SeatDrop.mammoth <- V.SeatDrop.boar;
V.Profiles.mammoth <- V.Profiles.boar;
local artID=function(id)
{
    if (M.MammothIDs.find(id)==null) return id;
    return M.Mounts[id].Undead?"ironmane_rotten_boar":"ironmane_boar";
};
local hasArt=V.hasMountArt, resolveLayer=V.resolveMountLayerBrush;
V.hasMountArt = function(id) {return hasArt.call(this,artID(id));};
V.resolveMountLayerBrush = function(id,part,variant=0) {return resolveLayer.call(this,artID(id),part,variant);};
foreach (id in M.MammothIDs) V.MountTierScale[id] <- M.Mounts[id].Tier==4?1.19:1.11;
M.saddlePenalty <- @(def) def==null?0:"MountFatPenalty" in def?def.MountFatPenalty:M.ArmorClasses[def.Class].MountFatPenalty;
M.mammothSnow <- function(tile)
{
    if (tile==null) return false;
    local tt=::Const.Tactical.TerrainType, st=::Const.Tactical.TerrainSubtype;
    foreach (name in ["Snow","LightSnow","Tundra"])
    {
        if (name in tt && tile.Type==tt[name]) return true;
        if (name in st && tile.Subtype==st[name] && tile.Subtype!=0) return true;
    }
    return false;
};
M.mammothAP <- function(costs,fast=false)
{
    local out=clone costs, tt=::Const.Tactical.TerrainType;
    if ("Swamp" in tt && tt.Swamp<out.len()) ++out[tt.Swamp];
    return out;
};
M.mammothWalker <- function(a)
{
    if (a==null || ::MSU.isNull(a)) return false;
    local st=this.getState(a);
    return st!=null && st.Riding ? st.Family.ID=="mammoth" : a.getSkills().hasSkill("racial.tundra_mammoth");
};
M.mammothStepAP <- function(a,tile,cost)
{
    local tt=::Const.Tactical.TerrainType;
    if (cost<=0 || tile==null || tile.Type==tt.Impassable || tile.Type==tt.DeepWater || tile.Type==tt.Swamp ||
        !this.mammothWalker(a) || !this.mammothSnow(tile)) return cost;
    return ::Math.max(2,cost-1);
};
M.moveWithTerrain <- function(a,tile,level,callback)
{
    if (!this.mammothWalker(a)) return callback.call(a,tile,level);
    local old=a.m.ActionPointCosts, step=this.mammothStepAP(a,tile,old[tile.Type]);
    if (step==old[tile.Type]) return callback.call(a,tile,level);
    a.m.ActionPointCosts=clone old;
    a.m.ActionPointCosts[tile.Type]=step;
    local result=null, caught=null;
    try {result=callback.call(a,tile,level);} catch (e) {caught=e;}
    a.m.ActionPointCosts=old;
    if (caught!=null) throw caught;
    return result;
};
local originalMove=M.applyMovement;
M.applyMovement = function(a,s)
{
    if (s==null || s.Family.ID!="mammoth") return originalMove.call(this,a,s);
    if (s.SavedMovement==null) s.SavedMovement={AP=a.m.ActionPointCosts,Fatigue=a.m.FatigueCosts,Levels=a.m.MaxTraversibleLevels};
    local path=a.getSkills().hasSkill("perk.pathfinder");
    a.m.ActionPointCosts=this.mammothAP(path?::Const.PathfinderMovementAPCost:s.SavedMovement.AP,path);
};
M.on("rider.attached",function(c)
{
    if (c.State.Family.ID!="mammoth") return;
    local a=c.Actor, p=a.getSkills();
    if (!p.hasSkill("actives.pale_mount_mammoth_sweep")) p.add(::new("scripts/skills/actives/pale_mount_mammoth_sweep"));
    if ("FH" in S && "addBehavior" in S.FH) S.FH.addBehavior(a);
});
foreach (event in ["rider.detached","rider.dismounted"])
    M.on(event,function(c)
    {
        if (c.State!=null && c.State.Family.ID=="mammoth") c.Actor.getSkills().removeByID("actives.pale_mount_mammoth_sweep");
    });
