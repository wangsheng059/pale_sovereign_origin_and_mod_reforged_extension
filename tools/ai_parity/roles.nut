// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63roles", "1.0.0", "AI parity: roles");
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
    T.registerGroup(mod, "g63roles", {
        Title = "AI parity: roles",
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
            local function check(id,u,target,expected=true)
            {
                local sk=u.getSkills().getSkillByID("actives."+id);
                c.ok(sk!=null,id+" granted");
                if (sk==null) return;
                local a=u.getTile(), b=target.getTile();
                local ok=sk.isUsable() && sk.isAffordable() && sk.onVerifyTarget(a,b);
                T.logPair("can_"+id,{owner=u.getID(),target=target.getID(),ap=sk.getActionPointCost(),fat=sk.getFatigueCost(),usable=ok?1:0});
                c.eq(ok,expected,id+" target gate");
            }
            local giant=spawn("wild_tundra_mammoth",0,3);
            local rock=spawn("wild_rock_unhold",0,-1);
            local pounce=spawn("orc_scar_snatcher",0,-3);
            check("mammoth_wild_charge",giant,hero);
            check("rock_unhold_quake",rock,hero);
            check("orc_scar_pounce",pounce,hero,false);
            dump(c,"rush",hero);
            T.despawnUnit(rock);
            check("orc_scar_pounce",pounce,hero);
            dump(c,"jump",hero);
            T.despawnUnit(giant);T.despawnUnit(pounce);
            local iron=spawn("orc_ironscar_ravager",1,0), lord=spawn("orc_skullsplitter_boss",-1,0);
            local fl=spawn("orc_bone_flayer",0,1,enemy,"dual");
            check("orc_ironscar_slam",iron,hero);
            check("fh_skull_crush",lord,hero);
            check("orc_flayer_rend",fl,hero);
            local race=iron.getSkills().getSkillByID("racial.orc_ironscar_berserk");
            local scar=iron.getSkills().getSkillByID("racial.orc_scarhide");
            race.onDamageReceived(hero,25,0);
            scar.onDamageReceived(hero,25,0);
            iron.getSkills().update();
            c.eq(race.m.Ire,1,"ire threshold");
            c.ok(iron.getSkills().hasSkill("effects.fh_pain"),"first loss");
            dump(c,"rend",hero);
            T.despawnUnit(iron);T.despawnUnit(lord);T.despawnUnit(fl);
            local reaver=spawn("orc_feral_boar_reaver",0,2);
            M.attach(reaver,M.newRecord("war_boar",{SkipTraits=true}),{Unit="",IsEnemyMount=true});
            reaver.getSkills().update();reaver.setActionPoints(9);
            local ride=reaver.getSkills().getSkillByID("racial.orc_feral_reaver");
            check("orc_reaver_hook_slash",reaver,hero,false);
            ride.onMovementStep(reaver.getTile(),0);ride.onMovementStep(reaver.getTile(),0);
            check("orc_reaver_hook_slash",reaver,hero);
            local howl=spawn("humans/barbarian_wolf_marauder",2,1);
            M.attach(howl,M.newRecord("tamed_direwolf",{SkipTraits=true}),{Unit="",IsEnemyMount=true});
            howl.getSkills().update();howl.setActionPoints(9);
            check("fh_wolf_howl",howl,howl);
            local wy=spawn("orc_mirefang_boss",1,2);
            local bog=spawn("orc_bog_unhold",-1,2);
            check("fh_wyvern_howl",wy,wy);
            dump(c,"reaver",hero);
            foreach (u in [reaver,howl,wy,bog]) T.despawnUnit(u);
            local eagle=spawn("barbarian_frost_eagle_rider",0,3);
            M.attach(eagle,M.newRecord("frost_eagle_mount",{SkipTraits=true}),{Unit="",IsEnemyMount=true});
            eagle.getSkills().update();eagle.setActionPoints(9);
            check("fh_eagle_dive",eagle,hero,false);
            S.Flight.enterAirborne(eagle,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="test"});
            eagle.getSkills().update();eagle.setActionPoints(9);
            c.ok(S.Flight.isAirborne(eagle),"riding eagle aloft");
            check("fh_eagle_dive",eagle,hero);
            dump(c,"eagle",hero);
            T.despawnUnit(eagle);
            local leader=spawn("skeleton_boss",0,1);
            local guard=spawn("rf_skeleton_heavy_elite",1,1);
            T.equipLoadout(guard,"scripts/items/weapons/arming_sword","scripts/items/shields/wooden_shield");
            guard.getSkills().update();
            local flags=leader.getFlags();
            flags.set("FH_EmperorPhase",1);
            local oldActive=f.Active;
            local session=f.battleSession("ai.undead",{Kind="undead",UID="undead",Epoch=1},"party",enemy);
            session.Objectives <- {};
            f.Active=session;
            check("pale_conqueror_imperial_edict",leader,leader);
            check("pale_conqueror_obelisk_cleave",leader,hero);
            dump(c,"imperium",hero);
            local left=leader.getActionPoints(), m=leader.getHitpointsMax();
            leader.setHitpoints(::Math.floor(m*0.60));
            f.checkEmperor(leader);
            c.eq(flags.getAsInt("FH_EmperorPhase"),2,"second phase");
            c.eq(leader.getActionPoints(),left,"current AP preserved");
            c.eq(leader.getActionPointsMax(),12,"new maximum");
            T.logPair("emperor",{hp=m,ap=left,phase=flags.getAsInt("FH_EmperorPhase"),cap=leader.getActionPointsMax()});
            local function after()
            {
                local bones1=spawn("rf_skeleton_heavy_elite",2,1);
                local bones2=spawn("rf_skeleton_heavy_elite",2,2);
                bones1.kill(null,null,::Const.FatalityType.None,true);
                bones2.kill(null,null,::Const.FatalityType.None,true);
                c.eq(f.guardCorpses(leader).len(),2,"two eligible imperial corpses");
                check("pale_conqueror_awaken_guard",leader,leader);
                dump(c,"wake",hero);
                local plan=f.guardPlan(leader);
                c.ok(f.awaken(leader,leader.getSkills().getSkillByID("actives.pale_conqueror_awaken_guard")),"actual summoning");
                local fresh=[];
                foreach (t in plan)
                {
                    local u=t.getEntity();
                    c.ok(u!=null && u.getFlags().has("FH_Summoned") && u.getFlags().has("PaleNoResurrection"),"summoned and sealed");
                    c.eq(u.getActionPoints(),0,"zero AP on entry");
                    fresh.push(u);
                }
                dump(c,"guards",hero);
                foreach (u in fresh) T.despawnUnit(u);
                f.Active=oldActive;
                T.despawnUnit(guard);T.despawnUnit(leader);
                local shaman=spawn("orc_shaman",1,1);
                local obj=::Tactical.getTileSquare(hero.getTile().SquareCoords.X,hero.getTile().SquareCoords.Y+1);
                if (!obj.IsEmpty) obj=hero.getTile().getNextTile(3);
                local mire=f.getHub("orc_mirefang");
                if (mire==null) mire={UID="orc_mirefang",Kind="orc_mirefang",Epoch=1};
                local tmp=f.battleSession("ai.mire",mire,"party",enemy);
                tmp.Objectives <- {};f.Active=tmp;
                c.ok(f.addObjective(tmp,"totem",obj,mire),"totem present");
                if (!hero.getSkills().hasSkill("actives.fh_sabotage")) hero.getSkills().add(::new("scripts/skills/actives/fh_sabotage"));
                hero.setActionPoints(9);hero.getSkills().update();shaman.getSkills().update();
                local skill=hero.getSkills().getSkillByID("actives.fh_sabotage");
                c.ok(skill.isUsable() && skill.onVerifyTarget(hero.getTile(),obj),"adjacent sabotage");
                dump(c,"totem",hero);
                obj.removeObject();f.Active=oldActive;
                T.despawnUnit(shaman);
                local a=spawn("bandit_thug",2,2), g=spawn("bandit_thug",2,3);
                foreach (north in [true,false])
                {
                    local order=::new("scripts/skills/actives/pale_fh_order");
                    order.configure(north);
                    a.getSkills().add(order);
                    a.getFlags().set("FH_Kind",north?"north":"south");
                    g.getFlags().set("FH_Kind",north?"north":"south");
                    a.getSkills().update();a.setActionPoints(9);
                    check(north?"pale_fh_marshal_rally":"pale_fh_vizier_decree",a,a);
                    c.eq(order.allies(a).len(),1,"one eligible soldier");
                    dump(c,north?"marshal":"vizier",hero);
                    a.getSkills().removeByID(order.getID());
                }
                T.despawnUnit(a);T.despawnUnit(g);
                hero.cancelAIControl();
                T.despawnUnit(hero);
                T.finishCase(637,"frontier_roles",c);
                _done();
            }
            T.waitUntilIdle(after);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
