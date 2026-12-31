// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63air", "1.0.0", "AI parity: flight");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    /*OFFLINE_SERIALIZERS*/
    local PF=::BGP.Autopilot.Frontline, E=::Elemental, enemy=::Const.Faction.Enemy, player=::Const.Faction.Player;
    local emit=null;
    local function dump(c,name,a)
    {
        local wire=PF.serializePublicLiveJsonStr(a,a.getAIAgent(),false,63);
        c.ok(wire!=null && wire.len()>0,name+" produced an offline board");
        if (wire==null) return;
        emit(name,wire);
    }
    emit=function(name,wire)
    {
        local chunk="", index=0;
        for (local i=0;i<wire.len();++i)
        {
            local ch=wire.slice(i,i+1);
            chunk += ch==" " ? "%20" : ch=="%" ? "%25" : ch;
            if (chunk.len()>=350 || i+1==wire.len())
            {
                T.logPair(name,{seq=index++,wire=chunk});
                chunk="";
            }
        }
    };
    local function ready(u,hero=false)
    {
        u.getSkills().onCombatStarted();
        u.getSkills().update();
        u.setHitpoints(u.getHitpointsMax());
        u.setActionPoints(u.getActionPointsMax());
        u.setFatigue(0);
        if (hero)
        {
            u.m.IsControlledByPlayer=true;
            u.enableAIControl();
        }
        local ag=u.getAIAgent();
        if (ag!=null) { M.AI.ensureAgentBehavior(ag,true); ag.onTurnStarted(); }
    }
    T.registerGroup(mod, "g63air", {
        Title = "AI parity: flight",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 14,
        ArenaH = 12,
        OnTactical = function( _ts, _arena, _done )
        {
            local x=_arena.X+4, y=_arena.Y+3, c=T.newChecker(), f=S.FH;
            local hero=T.spawnUnit("scripts/entity/tactical/player",player,x,y);
            hero.setStartValuesEx(["sellsword_background"],false);
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
            ready(hero,true);
            local function spawn(id,dx,dy,team=enemy,variant="")
            {
                local path="scripts/entity/tactical/"+(id.find("/")==null?"enemies/":"")+id;
                local u=T.spawnUnit(path,team,x+dx,y+dy);
                local k=u.ClassName;
                if (k in f.FrontierSpecies || k in f.FrontierLeaders)
                {
                    f.frontAttributes(u,k);
                    f.frontEquipment(u,k,variant);
                }
                ready(u);
                return u;
            }
            local A=S.Flight;
            local function flyer(mid,key,range)
            {
                local path=M.Mounts[mid].Undead?"enemies/skeleton_medium":"humans/barbarian_chosen";
                local u=T.spawnUnit("scripts/entity/tactical/"+path,enemy,x,y+range);
                T.equipLoadout(u,"scripts/items/weapons/arming_sword");
                M.attach(u,M.newRecord(mid,{SkipTraits=true,Traits=""}),{Unit="",IsEnemyMount=true});
                ready(u);
                local st=M.getState(u),skill=u.getSkills().getSkillByID("actives.pale_"+key);
                c.ok(st.Riding && skill!=null,mid+" granted "+key);
                if (skill!=null)
                {
                    if (A.isAirborne(u)) A.landActor(u,"probe",null,0);
                    u.setActionPoints(9);
                    u.getSkills().update();
                    local floorRange=skill.getMaxRange(), aim=hero;
                    c.ok(!A.isAirborne(u),mid+" grounded");
                    if (range<=floorRange && key!="eagle_mark")
                    {
                        c.ok(skill.onVerifyTarget(u.getTile(),hero.getTile()),mid+" ground target");
                        dump(c,mid+"_low",hero);
                    }
                    if (!A.isAirborne(u)) A.enterAirborne(u,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="test"});
                    u.setActionPoints(9);
                    u.getSkills().update();
                    local v=skill.getMaxRange(),ap=skill.getActionPointCost(),fat=0;
                    try {fat=skill.getMountFatigueCost();} catch(e) {}
                    local over=u.getSkills().getSkillByID("actives.pale_fly_over");
                    c.ok(over!=null && A.isAirborne(u),mid+" can hover");
                    local prices="",flying="";
                    for (local i=1;i<=4;++i)
                    {
                        local cost=A.getFlyOverCost(u,i);
                        prices+=cost.AP+",";
                        flying+=cost.MountFatigue+",";
                        c.eq(cost.MountFatigue,3*i,mid+" air stamina");
                        local to=::Tactical.getTileSquare(x+i,y+range);
                        c.eq(A.traceFlyOverPath(u.getTile(),to,u)!=null,u.getTile().getDistanceTo(to)==1,mid+" straight segments "+i);
                    }
                    c.ok(skill.isUsable() && skill.isAffordable(),mid+" can cast");
                    if (mid=="bone_dragon")
                    {
                        c.ok(!skill.onVerifyTarget(u.getTile(),hero.getTile()),mid+" wrong layer rejected");
                        aim=spawn("wild_wyvern_young",0,-1,player);
                        if (!A.isAirborne(aim)) A.enterAirborne(aim,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="test"});
                        aim.getSkills().update();
                    }
                    c.ok(skill.onVerifyTarget(u.getTile(),aim.getTile()),mid+" verified target");
                    T.logPair("ability_"+mid,{id=u.getID(),target=aim.getID(),key=skill.getID(),ap=ap,fat=fat,
                        steps=prices,flying=flying,minRange=skill.getMinRange(),maxRange=v,ground=floorRange});
                    dump(c,mid,hero);
                    if (key!="eagle_mark")
                    {
                        local t=skill.m.CooldownLeft;
                        skill.m.CooldownLeft=1;
                        c.ok(!skill.isUsable(),mid+" cooldown");
                        dump(c,mid+"_cd",hero);
                        skill.m.CooldownLeft=t;
                    }
                    if (mid=="bone_dragon") T.despawnUnit(aim);
                }
                T.despawnUnit(u);
            }
            flyer("wyvern_tamed","mount_wyvern_spit",2);
            flyer("ash_vulture","mount_vulture_ember",2);
            flyer("vampiric_bat_mount","mount_bat_shriek",3);
            flyer("bone_dragon","mount_bone_dragon_breath",2);
            flyer("golden_eagle","eagle_mark",3);
            local foe=spawn("wild_wyvern_young",0,2);
            dump(c,"young",hero);
            local p=::new("scripts/skills/effects/pale_wyvern_poison_effect");
            local scream=::new("scripts/skills/effects/pale_bat_shrieked_effect");
            local ini=hero.getInitiative(),br=hero.getBravery();
            hero.getSkills().add(p);
            hero.getSkills().add(scream);
            hero.getSkills().update();
            dump(c,"afflicted",hero);
            local loss=ini-hero.getInitiative(),brLoss=br-hero.getBravery(),hp=hero.getHitpoints();
            p.onWaitTurn();
            local post=hero.getHitpoints();
            p.onTurnEnd();
            c.eq(hero.getHitpoints(),post,"one poison pulse on wait and end");
            c.eq(p.m.TurnsLeft,2,"two pulses remain");
            c.ok(loss>0 && brLoss>0,"speed and resolve penalties");
            dump(c,"ticked",hero);
            T.logPair("poison",{ini=loss,br=brLoss,loss=hp-post,turns=p.m.TurnsLeft});
            T.despawnUnit(foe);
            hero.cancelAIControl();
            T.despawnUnit(hero);
            T.finishCase(639,"air_orders",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
