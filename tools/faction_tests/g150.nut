local mod = ::Hooks.register("z_tmp_cavalry_test_g150", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g150",{
        Title="Faction world 150", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local E=M.Enemies, defs=::Const.World.Spawn.Troops, W=::Const.World;
            local get=::World.getTime, now=100;
            ::World.getTime=function()
            {
                local t=get.call(::World), copy={};
                foreach (k in ["Days","Hours","Minutes","Seconds","TimeOfDay","IsDaytime","Time","SecondsPerDay","SecondsPerHour"])
                    try { copy[k] <- t[k]; } catch (ignored) {}
                copy.Days <- now;
                return copy;
            };
            T.caseRun(1500,"test_1500_units",function(c)
            {
                local ready={}, flags=world.getPlayer().getFlags();
                foreach(home,poor in F.LocalFoot)
                {
                    // Main factions keep separate field and garrison tables; wild homes end with two garrison lines.
                    local lines=[];
                    if(home in F.Lines)
                    {
                        foreach(line in F.Lines[home].Field) lines.push([line,false]);
                        foreach(line in F.Lines[home].Guard) lines.push([line,true]);
                    }
                    else foreach(i,line in F.WildLines[home]) lines.push([line,i>=F.WildLines[home].len()-2]);
                    foreach(i,row in lines)
                    {
                        local line=row[0], guard=row[1];
                        foreach(d in [30,60,100,125,151,201])
                        {
                            local s=F.prepareLocal(home,line,24,guard,d,840,flags,"patrol",E.makeRng(i*14+d),0);
                            if(s==null){ c.ok(false,"missing "+home+i+d);continue; }
                            local cost=0,tags="",x={}, beasts=0, handlers=0, shaman=0;
                            foreach(u in s)
                            {
                                cost+=u.Strength;
                                if(!(u.Script in ready)) { local actor=::new(u.Script);ready[u.Script] <- actor!=null; }
                                c.ok(ready[u.Script],"script exists");
                                if(u.Key=="BarbarianUnhold") ++beasts;
                                if(u.Key=="BarbarianBeastmaster") ++handlers;
                                if(u.Key=="OrcShaman") ++shaman;
                                if(guard) c.ok(u.Key!="NoblePegasusScout","no scouts");
                                local name=::split(u.Script,"/").top();
                                x[name] <- (name in x?x[name]:0)+1;
                            }
                            c.ok(cost<=840 && handlers==beasts && shaman<=(guard?1:0),"budget and duties");
                            if(d==125) { foreach(key,n in x) tags+=key+":"+n+",";
                                T.logPair("local",{home=home,i=i,n=s.len(),power=cost,units=tags}); }
                        }
                    }
                }
            });
            // Vanilla roaming tables, one row per faction; the mod no longer keeps its own copy.
            local roamers=[
                ["Bandits",["BanditRoamers","BanditRaiders"]],
                ["OrientalBandits",["NomadRoamers","NomadRaiders"]],
                ["Barbarians",["BarbarianRoamers","Barbarians","BarbarianRaiders"]],
                ["Orcs",["OrcRoamers","OrcScouts","OrcRaiders"]],
                ["Goblins",["GoblinRoamers","GoblinScouts","GoblinRaiders"]],
                ["Zombies",["Zombies","Necromancer"]],
                ["Undead",["UndeadArmy","UndeadScourge"]]
            ];
            T.caseRun(1501,"test_1501_natural",function(c)
            {
                local count=0;
                now=125;F.D.Day=125;
                foreach(line in roamers)
                {
                    if(!(line[0] in ::Const.FactionType)) continue;
                    local f=::World.FactionManager.getFactionOfType(::Const.FactionType[line[0]]);
                    if(f==null || ::MSU.isNull(f)) continue;
                    foreach(key in line[1]) if(key in W.Spawn)
                    {
                        local approved=0;
                        for(local j=0;j<6;++j)
                        {
                            local p=::World.spawnEntity("scripts/entity/world/party",world.getPlayer().getTile().Coords);
                            p.setFaction(f.getID());
                            W.Common.assignTroops(p,W.Spawn[key],300);
                            local flags=p.getFlags();
                            if(flags.has("FH_LocalLine")) {++count;++approved;}
                            local n=p.getTroops().len();
                            E.finalizeWorldEntity(p,{SpawnListID=key});
                            c.eq(p.getTroops().len(),n,"idempotent");
                            p.die();
                        }
                        T.logPair("assigned",{list=key,approved=approved});
                    }
                }
                local found=0, reformed=0;
                foreach(o in ::World.EntityManager.getLocations())
                {
                    if(o==null || ::MSU.isNull(o) || !o.isAlive() || !S.Difficulty.isEligibleScalingCamp(o)) continue;
                    ++found;
                    o.createDefenders();
                    if(o.getFlags().has("FH_LocalLine")) ++reformed;
                    if(found>=40) break;
                }
                T.logPair("defenders",{found=found,reformed=reformed});
                c.ok(count>0 && reformed>0,"field and camp hooks");
            });
            ::World.getTime=get;
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
