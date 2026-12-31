// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63nets", "1.0.0", "AI parity: nets");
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
    T.registerGroup(mod, "g63nets", {
        Title = "AI parity: nets",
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
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword","scripts/items/tools/throwing_net","scripts/items/armor/linen_tunic",null);
            hero.getItems().addToBag(::new("scripts/items/tools/throwing_net"));
            hero.getItems().addToBag(::new("scripts/items/tools/reinforced_throwing_net"));
            M.attach(hero,M.newRecord("vampiric_bat_mount",{SkipTraits=true,Traits=""}),{Unit="",IsEnemyMount=true});
            ready(hero,true);
            local A=S.Flight;
            local function up(u)
            {
                if (!A.isAirborne(u)) A.enterAirborne(u,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="test"});
                u.setActionPoints(9);
                u.setFatigue(0);
                u.getSkills().update();
                c.ok(A.isAirborne(u),"airborne");
            }
            local function target(mid,dy)
            {
                local u=T.spawnUnit("scripts/entity/tactical/humans/barbarian_chosen",enemy,x,y+dy);
                T.equipLoadout(u,"scripts/items/weapons/arming_sword",null, "scripts/items/armor/linen_tunic",null);
                if (mid!="") M.attach(u,M.newRecord(mid,{SkipTraits=true,Traits=""}),{Unit="",IsEnemyMount=true});
                ready(u);
                if (mid!="") up(u);
                return u;
            }
            local function check(name,u,immune=false)
            {
                local sk=hero.getSkills().getSkillByID("actives.throw_net");
                c.ok(sk!=null && sk.isUsable() && sk.isAffordable() && A.getSkillBlock(sk)==null,"ready "+name);
                local props=hero.getCurrentProperties();
                local hit=A.getNetHitchance(hero,u,sk), dist=hero.getTile().getDistanceTo(u.getTile());
                local can=sk.onVerifyTarget(hero.getTile(),u.getTile());
                local r=::Math.round(props.RangedSkill*props.RangedSkillMult).tointeger();
                local d=u.getCurrentProperties().getRangedDefense();
                local expected=immune?0:(!A.isAirborne(u)?100: ::Math.min(95,::Math.max(5,r-d-10*(dist-1))));
                T.logPair("net_"+name,{aim=can,hc=hit,rsk=r,rdef=d,ap=sk.getActionPointCost(),fat=sk.getFatigueCost(),dist=dist,heroAir=A.isAirborne(hero),targetAir=A.isAirborne(u)});
                c.eq(hit,expected,name+" native hit");
                c.ok(immune?!can:can,name+" target");
                dump(c,name,hero);
            }
            up(hero);
            local low=target("",2);
            check("ground",low);
            T.despawnUnit(low);
            local giant=target("bone_dragon",2);
            check("giant",giant,true);
            T.despawnUnit(giant);
            local bird=target("golden_eagle",2);
            check("cross",bird);
            A.landActor(hero,"probe",null,0);
            hero.setActionPoints(9);
            hero.getSkills().update();
            check("below",bird);
            T.despawnUnit(bird);
            hero.cancelAIControl();
            T.despawnUnit(hero);
            T.finishCase(649,"nets_and_layers",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
