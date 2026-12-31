// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63souls", "1.0.0", "AI parity: soul chain");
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
    T.registerGroup(mod, "g63souls", {
        Title = "AI parity: soul chain",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 14,
        ArenaH = 12,
        OnTactical = function( _ts, _arena, _done )
        {
            local c=T.newChecker(), leader=S.chief();
            local oldOath=S.get("Oath"), oldPending=S.get("PendingSoul"), oldMark=S.Battle.Mark, oldUse=S.Battle.SoulUsed;
            local flags=leader.getFlags(), had=flags.has("PaleSoulbound"), prior=flags.get("PaleSoulbound");
            local conf=::Autopilot.conf, enabled=true, oldAsc=S.isAscended;
            local spawned=[];
            try
            {
                ::Autopilot.conf = function(k) {return k=="paleAutoChain"?enabled:conf.call(::Autopilot,k);};
                S.set("PendingSoul",0);
                S.Battle.Mark=null;
                S.Battle.SoulUsed=false;
                S.set("Oath",S.Oath.Champion);
                local origin=leader.getTile(), point=null;
                for (local x=_arena.X;x<_arena.X+12;++x)
                    for (local y=_arena.Y;y<_arena.Y+10;++y)
                    {
                        local t=::Tactical.getTileSquare(x,y);
                        if (t.IsEmpty && (point==null || t.getDistanceTo(origin)<point.getDistanceTo(origin))) point=t;
                    }
                if (point==null || point.getDistanceTo(origin)>6)
                {
                    point=null;
                    for(local j=0;j<6;++j)
                    {
                        if (!origin.hasNextTile(j)) continue;
                        local t=origin.getNextTile(j);
                        if (!t.IsEmpty || t.Level!=origin.Level) continue;
                        point=t;break;
                    }
                }
                c.ok(point!=null && point.getDistanceTo(origin)<=6,"nearby legal tile");
                local priest=T.spawnUnit("scripts/entity/tactical/enemies/skeleton_priest",enemy,point.SquareCoords.X,point.SquareCoords.Y);
                spawned.push(priest);
                priest.setHitpoints(priest.getHitpointsMax());
                leader.setActionPoints(leader.getActionPointsMax());
                leader.setFatigue(0);
                leader.getSkills().update();
                local skill=leader.getSkills().getSkillByID("actives.pale_soul_chain");
                local function sample(name,want)
                {
                    local tile=priest.getTile();
                    local score=::BGP.Autopilot.Actions["actives.pale_soul_chain"].Score({},skill,tile);
                    local eligible=S.canMarkEnemy(priest);
                    local manual=skill.onVerifyTarget(leader.getTile(),tile);
                    T.logPair("check_"+name,{oath=S.oath(),auto=enabled,used=S.Battle.SoulUsed,score=score,manual=manual,
                        ready=S.canMarkSoul(),eligible=eligible,full=S.soulboundFull(S.chainClass(priest)),actor=priest.getID()});
                    c.eq(score>0,want,"automatic "+name);
                    dump(c,name,leader);
                }
                c.ok(S.mainPet()!=null && skill!=null,"active chief and pet");
                sample("champion",true);
                enabled=false; sample("off",false); enabled=true;
                S.set("PendingSoul",1);sample("pending",false);S.set("PendingSoul",0);
                S.set("Oath",S.Oath.Scourge);
                S.isAscended=function(){return false;};
                sample("scourge",true);
                flags.set("PaleSoulbound",S.chainClass(priest));
                sample("full",false);
                S.isAscended=function(){return true;};
                sample("ascended",true);
                priest.getFlags().set("FH_Summoned",true);
                sample("summoned",false);
                priest.getFlags().remove("FH_Summoned");
                S.Battle.SoulUsed=true;sample("used",false);
                local friend=T.spawnUnit("scripts/entity/tactical/enemies/zombie",player,_arena.X+6,_arena.Y+6);
                spawned.push(friend);
                friend.setHitpoints(friend.getHitpointsMax()-15);
                friend.setActionPoints(2);
                local pos=leader.getSkills().getSkillByID("actives.possess_undead");
                if (pos==null) {pos=::new("scripts/skills/actives/bgp_necro_possess_skill");leader.getSkills().add(pos);}
                local inf=leader.getSkills().getSkillByID("actives.bgp_necro_infusion");
                if (inf==null) {inf=::new("scripts/skills/actives/bgp_necro_infusion_skill");leader.getSkills().add(inf);}
                local function observe(name)
                {
                    friend.getSkills().update();
                    local st=friend.getCurrentProperties();
                    T.logPair("stats_"+name,{target=friend.getID(),source=leader.getID(),ap=friend.getActionPoints(),
                        apM=friend.getActionPointsMax(),hp=friend.getHitpoints(),init=st.Initiative,def=st.MeleeDefense,
                        rdef=st.RangedDefense,msk=st.MeleeSkill,minDamage=::Const.Combat.InjuryMinDamage,will=::BGP.Necro.getWill(leader),mult=st.DamageReceivedTotalMult});
                    dump(c,name,leader);
                }
                observe("plain");
                c.ok(pos.onUse(leader,friend.getTile()),"possession applied");
                observe("possessed");
                c.eq(friend.getActionPoints(),12,"possession fills AP to twelve");
                c.ok(inf.onUse(leader,friend.getTile()),"infusion applied");
                observe("infused");
                c.eq(friend.getActionPoints(),14,"new infusion adds AP once");
                local paid=friend.getActionPoints();
                friend.setActionPoints(paid-3);
                c.ok(inf.onUse(leader,friend.getTile()),"infusion renewed");
                observe("refreshed");
                c.eq(friend.getActionPoints(),paid-3,"no second gift of AP");
                local focus=leader.getSkills().getSkillByID("effects.possessing_undead");
                c.ok(focus!=null,"caster linked");
                if (focus!=null) focus.onDamageReceived(priest,::Const.Combat.InjuryMinDamage,0);
                leader.getSkills().collectGarbage();
                leader.getSkills().update();
                friend.getSkills().collectGarbage();
                observe("broken");
                c.ok(!friend.getSkills().hasSkill("effects.possessed_undead"),"injury breaks possession");
            }
            catch(e) {c.ok(false,"chain diagnostic: "+e);}
            ::Autopilot.conf=conf;
            S.isAscended=oldAsc;
            if (had) flags.set("PaleSoulbound",prior);else flags.remove("PaleSoulbound");
            S.set("Oath",oldOath); S.set("PendingSoul",oldPending);
            S.Battle.Mark=oldMark; S.Battle.SoulUsed=oldUse;
            foreach (u in spawned) T.despawnUnit(u);
            T.finishCase(650,"chain_action",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
