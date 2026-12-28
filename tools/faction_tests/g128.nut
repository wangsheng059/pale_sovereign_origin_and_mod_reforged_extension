local mod=::Hooks.register("z_tmp_cavalry_test_g128","1.0.0","Roster comparison at days 100 to 150");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, D=S.Difficulty;
    T.registerGroup(mod,"g128",{
        Title="Roster comparison at days 100 to 150", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local function recordRoster(o,kind,day,fac)
            {
                local roster=o.getTroops();
                if (roster==null || roster.len()==0) return;
                local all={}, strength=0, champs=0;
                foreach (u in roster)
                {
                    local key="Script" in u && u.Script!=null?::split(u.Script,"/").top():"unknown";
                    if ("FH_Profile" in u && u.FH_Profile!=null && u.FH_Profile.Mount!="") key+="@"+u.FH_Profile.Mount;
                    if ("Variant" in u && u.Variant!=null && u.Variant>0) ++champs;
                    all[key] <- (key in all ? all[key] : 0)+1;
                    if ("Strength" in u && u.Strength!=null) strength+=u.Strength;
                }
                local tags="";
                foreach (key,n in all) tags+=key+":"+n+",";
                T.logPair("formation",{day=day,fac=fac,mode=kind,id=o.getID(),n=roster.len(),power=strength,champ=champs,roster=tags});
            }
            local function recordFront(day)
            {
                local seen={}, names={};
                foreach (k,v in ::Const.FactionType) if (typeof v=="integer" && k!="COUNT") names[v] <- k;
                foreach (f in ::World.FactionManager.getFactions())
                {
                    if (f==null || ::MSU.isNull(f)) continue;
                    local ft=f.getType(), name=ft in names?names[ft]:"other";
                    foreach (o in f.getUnits())
                    {
                        if (o==null || ::MSU.isNull(o) || !o.isAlive() || !o.isParty() || o.getID() in seen) continue;
                        seen[o.getID()] <- true;
                        local flags=o.getFlags();
                        recordRoster(o,flags.has("FH_FieldHome")?"band":flags.has("FH_Group")?"ordered":o.isAlliedWithPlayer()?"friendly":"field",day,name);
                    }
                }
                foreach (o in ::World.EntityManager.getLocations())
                {
                    if (o==null || ::MSU.isNull(o) || !o.isAlive() || !S.Difficulty.isEligibleScalingCamp(o)) continue;
                    local f=::World.FactionManager.getFaction(o.getFaction());
                    if (f==null || ::MSU.isNull(f)) continue;
                    local ft=f.getType();
                    recordRoster(o,"camp",day,ft in names?names[ft]:"other");
                }
            }
            local get=::World.getTime, now=100;
            ::World.getTime=function()
            {
                local t=get.call(::World), copy={};
                foreach (k in ["Days","Hours","Minutes","Seconds","TimeOfDay","IsDaytime","Time","SecondsPerDay","SecondsPerHour"])
                    try { copy[k] <- t[k]; } catch (ignored) {}
                copy.Days <- now;
                return copy;
            };
            T.caseRun(1280,"test_1280_native_and_camps",function(c)
            {
                local curve=D.getBaseExtraMult, ramp=D.fieldPressure;
                local band=::World.FactionManager.getFactionOfType(::Const.FactionType.Bandits);
                foreach (source in F.Outriders)
                {
                    if (!(source[0] in ::Const.FactionType)) continue;
                    local f=::World.FactionManager.getFactionOfType(::Const.FactionType[source[0]]);
                    if (f==null || ::MSU.isNull(f)) continue;
                    local roster=null;
                    foreach (key in source[1]) if (key in ::Const.World.Spawn) { roster=::Const.World.Spawn[key];break; }
                    if (roster==null) continue;
                    foreach (budget in [180,300,600])
                    {
                        local avg=[];
                        for (local j=0;j<2;++j)
                        {
                            D.getBaseExtraMult=j==0?@(_day=null) 1.30:curve;
                            D.fieldPressure=j==0?@(_day) 0.0:ramp;
                            local sum=0.0, units=0;
                            for (local i=0;i<12;++i)
                            {
                                local party=::World.spawnEntity("scripts/entity/world/party",world.getPlayer().getTile().Coords);
                                party.setFaction(f.getID());
                                ::Const.World.Common.assignTroops(party,roster,budget);
                                local troops=party.getTroops();
                                foreach (u in troops) sum+=u.Strength;
                                units+=troops.len();
                                if (j==1 && i==0) recordRoster(party,"probe"+budget,100,source[0]);
                                party.die();
                            }
                            avg.push([sum/12,units/12.0]);
                        }
                        T.logPair("opposition",{fac=source[0],budget=budget,before=avg[0][0],after=avg[1][0],beforeSize=avg[0][1],afterSize=avg[1][1]});
                        c.ok(avg[0][0]>0 && avg[1][0]>0,"generated "+source[0]);
                    }
                }
                D.getBaseExtraMult=curve;
                D.fieldPressure=ramp;
                foreach (day in [100,125,150])
                {
                    now=day;
                    local n=0, supported=0;
                    foreach (loc in ::World.EntityManager.getLocations())
                    {
                        if (!D.isEligibleScalingCamp(loc)) continue;
                        local resource=loc.m.Resources;
                        loc.m.LastSpawnTime=-10000.0;
                        loc.createDefenders();
                        c.eq(loc.m.Resources,resource,"static resources restored");
                        if (loc.getFaction()==::World.FactionManager.getFactionOfType(::Const.FactionType.Orcs).getID())
                        {
                            local guard=loc.getTroops();
                            local shamans=guard.filter(@(_,u) u.Script==::Const.World.Spawn.Troops.OrcShaman.Script).len();
                            c.ok(shamans<=S.FlightContent.shamanLimit(guard.len(),true),"final escort "+loc.getID()+" size="+guard.len()+" shaman="+shamans);
                        }
                        if (loc.getID()==18501 && day==150)
                            T.logPair("post_theme",{n=loc.getTroops().len(),shamans=loc.getTroops().filter(@(_,u) u.Script==::Const.World.Spawn.Troops.OrcShaman.Script).len()});
                        if (loc.getFaction()==::World.FactionManager.getFactionOfType(::Const.FactionType.Goblins).getID())
                        {
                            local bats=0, before=[];
                            foreach (u in loc.getTroops())
                            {
                                before.push(u);
                                if (u.Script.find("goblin_bat_rider")!=null || u.Script.find("goblin_sky_hunter")!=null) ++bats;
                            }
                            if (bats) ++supported;
                            S.FlightContent.injectFactionAirSupport(loc);
                            c.eq(loc.getTroops().len(),before.len(),"rechecking leaves size unchanged");
                            foreach (i,tr in before) c.ok(loc.getTroops()[i]==tr,"rechecking leaves troops unchanged");
                        }
                        ++n;
                    }
                    c.ok(supported>0,"regenerated defenders retain bat eligibility on day "+day);
                    c.ok(n>8,"hostile camps");
                    F.D.Day=day;
                    recordFront(day);
                }
                local gob=::World.FactionManager.getFactionOfType(::Const.FactionType.Goblins);
                local desc=null;
                foreach (entry in F.Outriders) if (entry[0]=="Goblins") desc=entry;
                now=125;
                F.D.Day=now;
                local patrols=0, bats=0, hunters=0, withAir=0, men=0;
                for (local n=0;n<32;++n)
                {
                    local p=F.sendFieldBand(gob,desc,world.getPlayer().getTile(),100+n,now);
                    if (p==null) continue;
                    local previous=bats+hunters;
                    ++patrols;
                    foreach (u in p.getTroops())
                    {
                        ++men;
                        if (u.Script.find("goblin_bat_rider")!=null) ++bats;
                        if (u.Script.find("goblin_sky_hunter")!=null) ++hunters;
                    }
                    if (bats+hunters>previous) ++withAir;
                    p.die();
                }
                T.logPair("field_bats",{groups=patrols,airGroups=withAir,basic=bats,elite=hunters,total=men});
                c.ok(withAir>0 && withAir<patrols,"local patrols allow mixed and grounded goblin rosters");
            });
            ::World.getTime=get;
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
