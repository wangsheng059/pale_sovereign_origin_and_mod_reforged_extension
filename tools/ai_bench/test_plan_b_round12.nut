// Run with sq from mod_src. Mock the board and navigation, not the Plan B client.
::BGP <- {HooksMod={queue=function(...) {},hook=function(k,fn){}},Autopilot={Frontline={isCasterRole=@(u) false,isRangedRole=@(u)false}},hasShield=@(u) false};
::Autopilot <- {conf=@(k) true};
::MSU <- {isNull=@(u) u==null};
::Const <- { ItemSlot={Accessory=8,Bag=3,Mainhand=1,Offhand=2},SkillType={Active=1},Faction={Player=1},MoraleState={Fleeing=0},Movement={AutoEndTurnBelowAP=1},AI={Behavior={Score={Zero=0}}}};
::Math <- {maxf=@(a,b)a>b?a:b,max=@(a,b)a>b?a:b,min=@(a,b)a<b?a:b,floor=floor};
::Hooks <- {QueueBucket={VeryLate=1},hasMod=@(k)false};
::Time <- {getRound=@()3};
::inherit <- @(path,obj)obj;
local exitTile={ID=86,Level=1,SquareCoords={X=4,Y=6},Properties={Effect=null},IsEmpty=true,IsOccupiedByActor=false,IsDiscovered=true,IsVisibleForPlayer=true,getZoneOfControlCountOtherThan=@(f)0,hasNextTile=@(d)false};
local start={ID=106,Level=1,SquareCoords={X=5,Y=6},Properties={Effect={Type="fire"}},getDistanceTo=@(t)t.ID==206?5:6,getZoneOfControlCountOtherThan=@(f)0,hasNextTile=@(d)d==0,getNextTile=@(d)exitTile};
local at=start;
local nav={can=true,findPath=function(a,b,c,d){return this.can;},getCostForPath=@(a,s,ap,fat){IsComplete=true,End=exitTile}};
local skill={sid="actives.slash",cost=0,isHidden=@()false,isUsable=@()true,isAffordable=@()true,isUsableOn=@(d,o)true,getActionPointCost=@()4,getFatigueCost=function(){return this.cost;},getID=function(){return this.sid;}};
local sk={hasSkill=@(k)false,getSkillByID=@(k) k==skill.sid?skill:null,getAllSkillsOfType=@(k)[]};
local items={getItemAtSlot=@(k)null,getAllItemsAtSlot=@(k)[]};
local prop={IsStunned=false,IsRooted=false,IsImmuneToFire=false};
local a={m={},ap=1,getSkills=@()sk,getItems=@()items,getFaction=@()1,isAlive=@()true,isDying=@()false,isPlacedOnMap=@()true,getID=@()100,getMoraleState=@()3,getTile=@()at,getFatigue=@()0,getFatigueMax=@()100,getHitpointsPct=@()1.0,isWaitActionSpent=@()true,getActionPointsMax=@()9,getActionPoints=function(){return this.ap;},getAlliedFactions=@()[],getCurrentProperties=@()prop,isArmedWithRangedWeapon=@()false};
local foe=clone a;
foe.getTile=@(){ID=206,Level=0,IsVisibleForPlayer=true};
foe.isAlliedWith <- @(x)false;
local foe2=clone foe;
foe2.getTile=@(){ID=226,Level=0};
::Tactical <- {State={isAutoRetreat=@()false},TurnSequenceBar=null,getNavigator=@()nav,getEntityByID=@(id)id==200?foe:null,isValidTileSquare=@(x,y)x==4 && y==6,getTileSquare=@(x,y)exitTile,getMapSize=@(){X=20,Y=20}};
dofile("rules/perks/mod_bg_unique_perks/autopilot/micro_rollout.nut");
dofile("rules/perks/scripts/ai/bgp_autopilot_frontline.nut");
local F=::BGP.Autopilot.Frontline;
F.Rollout.ServerOnline=true;
local st={PlanBAtomicCmd=null,PlanBAtomicDone={},PlanBMacroRounds={},PlanBFollowUp=null};
local info={Enemies=[foe,foe2],Brothers=[],HoldingHighGroundDef=true,SquadMinLvl=1};
F.battleState <- @()st;
F.assessBattle <- @(a,b)info;
F.planBStateSig=@(a)"sig";
F.navSettings <- @(a,n){};
F.applyRoleAndBagParity <- function(a,b,c){};
F.shouldActorHold <- @(a,b){Info=info};
F.canMeaningfullyWait <- @(a)false;
F.Perf <- {PlanBAtomicOverrides=0,PlanBAtomicFallbacks=0,PlanBFollowUpDrops=0};
local front=::bgp_autopilot_frontline;
front.getAgent <- @(){adjustCameraToTarget=@(t)null,declareAction=@()null};
foreach(ap in [1,2,3]){
    a.ap=ap;
    assert(F.shouldQueryPlanB(a,{})=="atomic");
    nav.can=false;
    assert(F.shouldQueryPlanB(a,{})==null);
    nav.can=true;
    prop.IsImmuneToFire=true;
    assert(F.shouldQueryPlanB(a,{})==null);
    prop.IsImmuneToFire=false;
    prop.IsRooted=true;
    assert(F.shouldQueryPlanB(a,{})==null);
    prop.IsRooted=false;
}
start.Properties.Effect=null;
a.ap=2;
assert(F.shouldQueryPlanB(a,{})==null);
start.Properties.Effect={Type="火焰",Timeout=5};
st.PlanBAtomicDone={};
a.ap=2;
assert(F.shouldQueryPlanB(a,{})=="atomic");
st.PlanBAtomicCmd={Kind="move_retreat",DestX=4,DestY=6,TargetExtID=-1,Round=3,ActorID=100,SkillID=""};
assert(front._onEvaluateInner(a)==5600);
st.PlanBAtomicCmd=null;
start.Properties.Effect={Type="fire"};
st.PlanBAtomicDone["3:100:1"] <- {AP=5,TileID=106,EquipSig="sig",Count=1,BskUsed=false};
assert(F.shouldQueryPlanB(a,{})=="atomic");
st.PlanBAtomicDone["3:100:1"].AP=2;
assert(F.shouldQueryPlanB(a,{})==null);
st.PlanBAtomicDone={};
local cmd={Kind="move_retreat",DestX=4,DestY=6,TargetExtID=-1,Round=3,ActorID=100,SkillID=""};
st.PlanBAtomicCmd=cmd;
a.ap=1;
::Const.Movement.AutoEndTurnBelowAP=2;
assert(front._onEvaluateInner(a)==5600);
a.ap=3;
local received=null;
F.recordPlanBExecAudit=function(s,status,c,sid,id,x,y,reason,delta=null){received={status=status,x=x,y=y,why=reason,delta=delta};};
local partial=clone exitTile;
partial.ID=107;
partial.SquareCoords={X=5,Y=7};
// Keep the real execution path. Only the engine navigator supplies a simulated endpoint.
local arrive=null, travelCount=0, parked=0;
F.markPlanBParkedTile <- function(actor,tile){parked++;};
nav.getCostForPath=@(a,s,ap,fat){IsComplete=true,End=exitTile,Tiles=1};
nav.travel <- function(actor,ap,fat){travelCount++;at=arrive;return false;};
front.m.IsFirstExecuted <- true;
foreach(ap in [1,2,3]){
    parked=0;
    foreach(end in [partial,exitTile,start]){
        at=start;
        a.ap=ap;
        received=null;
        start.Properties.Effect={Type="火焰",Timeout=5};
        arrive=end;
        st.PlanBAtomicCmd=null;
        assert(F.shouldQueryPlanB(a,{})=="atomic");
        st.PlanBAtomicCmd=cmd;
        assert(front._onEvaluateInner(a)==5600);
        front.m.IsFirstExecuted=true;
        assert(!front.onExecute(a));
        assert(front.onExecute(a));
        if (end==partial)
            assert(received.status=="executed" && received.why=="move_partial" && received.x==5 && received.y==7 && received.delta.move_complete==0 && parked==0);
        else if (end==exitTile)
            assert(received.status=="executed" && received.delta.move_complete==1 && received.x==4 && parked==1);
        else
            assert(received.status=="rejected" && received.why=="move_no_progress");
    }
}
assert(travelCount==9);
local used=null, uses=0;
skill.use <- function(dest){used=dest;uses++;return true;};
skill.getDelay <- @()0;
skill.isUsableOn = @(dest,origin=null) true;
a.isHiddenToPlayer <- @()true;
skill.m <- {IsTargeted=true};
a.ap=9;
foreach(k in ["uc_consume_life","uc_wave_of_terror","uc_funeral_shrouds","uc_blood_flight","uc_infect_corpse","uc_necrosavant_bite","uc_raise_dead"]){
    cmd.Kind=k;
    cmd.SkillID="actives."+k;
    cmd.TargetExtID=k=="uc_necrosavant_bite"?200:-1;
    skill.sid=cmd.SkillID;
    skill.m.IsTargeted = k!="uc_consume_life" && k!="uc_wave_of_terror" && k!="uc_funeral_shrouds";
    st.PlanBAtomicCmd=cmd;
    assert(front._onEvaluateInner(a)==5800 && front.m.Skill==skill);
    used=null;
    assert(front.onExecute(a));
    assert(received.status=="executed" && used!=null);
    if (k=="uc_necrosavant_bite") assert(used.ID==206);
    else if (k=="uc_infect_corpse" || k=="uc_blood_flight" || k=="uc_raise_dead") assert(used.ID==86);
    else assert(used.ID==106);
}
assert(uses==7);
st.PlanBAtomicCmd=cmd;
assert(front._onEvaluateInner(a)==5800);
skill.cost=20;
assert(front.onExecute(a));
assert(received.status=="rejected" && received.why=="uc_paid_summon_disabled" && uses==7);
assert(F.resolvePlanBUC(a,cmd).Error=="uc_paid_summon_disabled");
cmd.Kind="uc_summon_minion";
assert(F.resolvePlanBUC(a,cmd).Error=="uc_item_summon_disabled");
cmd.Kind="uc_blood_flight";
assert(F.resolvePlanBUC(a,cmd).Error=="uc_skill_mismatch");
cmd.SkillID="actives.darkflight";
skill.sid="actives.darkflight";
skill.cost=1;
skill.m.IsTargeted=true;
local dfRes=F.resolvePlanBUC(a,cmd);
assert(dfRes.Error=="" && dfRes.Skill==skill && dfRes.Tile.ID==86);
// Stop at the rejection handler so ordinary fallback AI cannot mask the guard.
F.handlePlanBCommandRejected <- function(actor,agent,state,action,reason){throw reason;};
local expectReject=function(reason){
    st.PlanBAtomicCmd=cmd;
    local rejected=null;
    try { front._onEvaluateInner(a); } catch (e) { rejected=e; }
    if (rejected!=reason) print("Unexpected rejection: "+rejected+"\n");
    assert(rejected==reason);
};
cmd.Kind="move_retreat";
cmd.TargetExtID=-1;
cmd.SkillID="";
start.Properties.Effect=null;
expectReject("move_high_ground_guard");
cmd.Kind="move_screen";
expectReject("move_high_ground_guard");
// Any pure-move kind escaping Chinese fire must bypass high-ground guard at 1 AP and 2 AP, while burning dests reject.
start.Properties.Effect={Type="火焰",Timeout=3};
exitTile.Level=0;
info.SquadMinLvl=0;
foreach(mk in ["move_screen","move_cover"]){
    cmd.Kind=mk;
    foreach(ap in [1,2]){
        a.ap=ap;
        st.PlanBAtomicCmd=cmd;
        assert(front._onEvaluateInner(a)==5600);
    }
}
exitTile.Properties.Effect={Type="火焰",Timeout=2};
cmd.Kind="move_screen";
a.ap=2;
expectReject("move_destination_burning");
exitTile.Properties.Effect=null;
exitTile.Level=1;
info.SquadMinLvl=1;
start.Properties.Effect=null;
a.ap=9;

// The pre-swap cost gate must agree with the live quote at the 23 fatigue boundary.
::Math.abs <- @(n)n<0?-n:n;
::Math.round <- @(n)floor(n+0.5);
::Math.ceil <- @(n)::ceil(n);
::Hooks.hasMod=@(id)id=="mod_reforged";
::Const.Items <- {WeaponType={Cleaver=1,Axe=2,Dagger=3,Flail=4,Hammer=5,Mace=6,Spear=7,Sword=8}};
local whip={getID=@()"weapon.battle_whip",getBlockedSlotType=@()0,isDoubleGrippable=@()true,isWeaponType=@(t)t==1};
items.getAllItemsAtSlot=@(slot)[whip];
items.isActionAffordable <- @(list)true;
items.getActionCost <- @(list)0;
prop.FatigueEffectMult <- 1.0;
prop.IsImmuneToDisarm <- false;
prop.getVision <- @()7;
a.isDisarmed <- @()false;
foe.isDisarmed <- @()false;
foe.getMainhandItem <- @(){};
foe.getID=@()200;
start.hasLineOfSightTo <- @(t,v)true;
start.getDistanceTo=@(t)2;
sk.hasSkill=@(id)id=="special.double_grip";
cmd.Kind="disarm";
cmd.SkillID="bag:disarm";
cmd.TargetExtID=200;
cmd.Gap <- 2;
a.ap=5;
a.getFatigue=@()78;
expectReject("bag_cmd_unusable:bag:disarm");
a.getFatigue=@()77;
st.PlanBAtomicCmd=cmd;
assert(front._onEvaluateInner(a)==5800 && front.m.WeaponToEquip==whip && front.m.PlanBBagStep2.TargetExtID==200);
print("PASS: Plan B round 12 client checks\n");
