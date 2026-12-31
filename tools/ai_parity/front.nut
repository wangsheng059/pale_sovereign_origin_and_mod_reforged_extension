// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63front", "1.0.0", "AI parity: front");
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
    T.registerGroup(mod, "g63front", {
        Title = "AI parity: front",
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
                if (k in f.FrontierSpecies)
                {
                    f.frontAttributes(u,k);
                    f.frontEquipment(u,k,variant);
                }
                ready(u);
                return u;
            }
            local mam=spawn("wild_tundra_mammoth",0,1);
            local rock=spawn("wild_rock_unhold",1,1);
            local bog=spawn("orc_bog_unhold",1,0);
            local line=f.mammothLine(mam,hero,mam.getTile());
            c.eq(line.Steps,3,"clear lane");
            c.eq(f.mammothLine(mam,rock,mam.getTile()).Mode,"giant","rock fixed");
            local slot=rock.getSkills().getSkillByID("actives.rock_unhold_quake");
            slot.m.Until=::Time.getRound()+2;
            f.frontStatus(mam,"shaken",2);
            f.ensurePlayerFrontierField();
            hero.getSkills().update();
            local t0=hero.getTile(), p0=t0.Properties, m0=hero.getCurrentProperties().MeleeDefense, ap0=hero.getActionPointCosts()[t0.Type];
            f.frontHit(bog,bog.getSkills().getSkillByID("actives.bog_unhold_mire_slam"),hero,::Const.BodyPart.Body,1,1);
            local has=p0.has("FH_MudUntil"), direct="FH_MudUntil" in p0, val=has?p0.get("FH_MudUntil"):-1;
            T.logPair("mud",{has=has?1:0,field=hero.getSkills().hasSkill("effects.fh_frontier_field")?1:0,slot=direct?1:0,
                visible=t0.IsVisibleForPlayer?1:0,until=val,round=::Time.getRound(),
                ap=hero.getActionPointCosts()[t0.Type]-ap0,def=hero.getCurrentProperties().MeleeDefense-m0});
            c.eq(hero.getActionPointCosts()[t0.Type]-ap0,2,"mire AP");
            c.eq(hero.getCurrentProperties().MeleeDefense-m0,-10,"mire defense");
            c.eq(val,::Time.getRound()+2,"two rounds of mud");
            dump(c,"giants",hero);
            local saved=::Time.getRound, start=saved();
            ::Time.getRound=@() start+2;
            hero.getSkills().update();
            c.eq(hero.getActionPointCosts()[t0.Type],ap0,"mud expired");
            c.eq(hero.getCurrentProperties().MeleeDefense,m0,"mire defense expired");
            ::Time.getRound=saved;
            hero.getTile().Properties.remove("FH_MudUntil");
            hero.getSkills().update();
            local link=spawn("bandit_thug",0,-2);
            line=f.mammothLine(mam,hero,mam.getTile());
            c.eq(line.Mode,"actor","second hit");
            c.eq(line.Steps,1,"one step before collision");
            T.logPair("line",{steps=line.Steps,left=line.Left,drop=line.Fall,secondary=line.Other.getID()==link.getID()?1:0});
            dump(c,"lineup",hero);
            T.despawnUnit(link);
            T.despawnUnit(rock);
            T.despawnUnit(bog);
            foreach (id in M.MammothIDs)
            {
                local rec=M.newRecord(id,{SkipTraits=true,Traits="siege_tusks"});
                local high=M.Mounts[id].Tier==4;
                rec.Armor=high?"mammoth_iron_spiked_barding":"mammoth_hide_war_harness";
                rec.ArmorVal=high?165:95;
                M.attach(hero,rec);
                hero.getSkills().update();
                hero.setActionPoints(hero.getActionPointsMax());
                local st=M.getState(hero), mt=hero.getSkills().getSkillByID("actives.pale_mount_mammoth_sweep");
                c.ok(st!=null && st.Riding && mt!=null,id+" mount and sweep");
                local size=f.bodySize(hero);
                c.eq(size,high?11:9,id+" mounted size");
                T.logPair("mount_"+id,{size=size,shield=M.Traits.hasTrait(st.Record,"siege_tusks")?30:25,
                    fat=M.chargeCost(st,hero).MountFatigue,baseFat=M.chargeCost(st,null).MountFatigue,share=M.shareOf("mammoth",st.Rider,id,st.Record)});
                dump(c,"seat_"+id,hero);
                M.detach(hero);
            }
            T.despawnUnit(mam);
            local function group(name,ids)
            {
                local us=[];
                foreach (i,id in ids)
                {
                    local u=spawn(id,1+i%3,i/3,enemy,id=="orc_bone_flayer"?"dual":"");
                    us.push(u);
                }
                dump(c,name,hero);
                foreach (u in us) T.despawnUnit(u);
            }
            group("scars",["orc_bone_flayer","orc_ironscar_ravager","orc_crimson_chanter","orc_scar_snatcher","orc_feral_boar_reaver","orc_shaman"]);
            group("north",["humans/barbarian_firstborn","wildman_skald","humans/barbarian_wolf_marauder","barbarian_frost_eagle_rider"]);
            group("kings",["orc_skullsplitter_boss","orc_bloodfang_boss","orc_mirefang_boss","barbarian_khan_boss"]);
            hero.cancelAIControl();
            T.despawnUnit(hero);
            T.finishCase(636,"frontier_actions_and_mounts",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
