// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63tame", "1.0.0", "AI parity: taming");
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
    T.registerGroup(mod, "g63tame", {
        Title = "AI parity: taming",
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
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/linen_tunic",null);
            ready(hero,true);
            local beast=T.spawnUnit("scripts/entity/tactical/enemies/wild_wyvern_young",enemy,x,y+1);
            ready(beast);
            if (S.Flight.isAirborne(beast)) S.Flight.landActor(beast,"probe",null,0);
            T.ensureVisible(hero,beast.getTile());
            local human=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",enemy,x,y-1);
            ready(human);
            T.ensureVisible(hero,human.getTile());
            local sk=hero.getSkills().getSkillByID("actives.companions_tame");
            c.ok(sk!=null,"natural companion skill");
            if (sk!=null)
            {
                c.ok(!sk.isHidden() && sk.isUsable() && sk.isAffordable(),"tamer and destination eligible");
                c.ok(!sk.isUsableOn(human.getTile(),hero.getTile()),"human is not prey");
                c.ok(sk.onVerifyTarget(hero.getTile(),beast.getTile()),"verified beast "+sk.m.acLastReject);
                c.ok(sk.isUsableOn(beast.getTile(),hero.getTile()),"adjacent live wyvern "+sk.m.acLastReject);
                local function snap(name)
                {
                    local pct=sk.getTameChancePct(beast);
                    T.logPair("tame_"+name,{actor=hero.getID(),target=beast.getID(),hp=beast.getHitpoints(),
                        resolve=hero.getCurrentProperties().getBravery(),ap=sk.getActionPointCost(),fat=sk.getFatigueCost(),
                        odds=(pct*10.0).tointeger(),usable=sk.isUsableOn(beast.getTile(),hero.getTile())});
                    dump(c,name,hero);
                }
                snap("healthy");
                local ap=hero.getActionPoints(), fat=hero.getFatigue();
                local quote=sk.getActionPointCost(), tired=sk.getFatigueCost();
                // At full health the chance is zero. Never create a companion or a stash entry.
                c.eq(sk.getTameChancePct(beast),0.0,"no tame at full health");
                if (sk.getTameChancePct(beast)==0.0)
                {
                    c.ok(sk.use(beast.getTile()),"failed attempt counts as a use");
                    c.eq(hero.getActionPoints(),ap-quote,"failure costs AP");
                    c.eq(hero.getFatigue(),fat+tired,"failure costs fatigue");
                    c.ok(beast.isAlive(),"failure keeps the target");
                }
                hero.setActionPoints(ap);
                hero.setFatigue(fat);
                beast.setHitpoints(::Math.max(1,beast.getHitpointsMax()/2));
                hero.getSkills().update();
                c.ok(sk.getTameChancePct(beast)>0.0,"wounded target gains chance");
                snap("wounded");
                beast.getSkills().add(::new("scripts/skills/effects/net_effect"));
                beast.getSkills().update();
                c.ok(beast.getCurrentProperties().IsRooted,"held by a net");
                snap("held");
                hero.getFlags().set("PalePermanentUndead",true);
                c.ok(sk.isHidden(),"permanent undead cannot tame");
                hero.getFlags().remove("PalePermanentUndead");
            }
            hero.cancelAIControl();
            T.despawnUnit(human);
            T.despawnUnit(beast);
            T.despawnUnit(hero);
            T.finishCase(655,"taming",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
