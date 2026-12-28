local mod = ::Hooks.register("z_tmp_cavalry_test_g57", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g57",{
        Title="Faction world 57", Kind="world", Scenario="scenario.early_access", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local FC=S.FlightContent, E=M.Enemies, Tps=::Const.World.Spawn.Troops, rng=E.makeRng(6721417);
            local north=F.hubs("north")[0],south=F.hubs("south")[0],court=F.getHub("court"),d0=F.D.Day;
            local counts={Orc=30,ShamanDuty=true,Goblin=0,Noble=0,Zombie=0,Ancient=0,Blood=0};
            T.caseRun(571,"test_571_slot_weights",function(c)
            {
                local old=F.D.Court.Faction;
                F.D.Court.Faction="bat";
                foreach (day in [100,150])
                {
                    local result={Day=day,N=10000,Scout=0,Pegasus=0,Gryphon=0,Gold=0,Hunter=0,Elite=0,Wrong=0};
                    for (local i=0;i<result.N;++i)
                    {
                        local pick=F.chooseRider(north,true,0,600,day,"patrol",rng);
                        if (pick[0]=="scout")++result.Scout;
                        if (pick[0]=="pegasus")++result.Pegasus;
                        if (pick[0]=="gryphon")++result.Gryphon;
                        if (F.chooseRider(south,true,0,600,day,"patrol",rng)[1]=="golden_eagle") ++result.Gold;
                        if (F.chooseRider(court,true,0,600,day,"patrol",rng)[0]=="hunter") ++result.Hunter;
                        if (F.chooseRider(court,true,0,600,day,"wing_raid",rng)[0]=="hunter") ++result.Elite;
                        if (F.chooseRider(north,true,0,419,day,"patrol",rng)[0]=="gryphon") ++result.Wrong;
                    }
                    T.logPair("wings_"+day,result);
                    c.eq(result.Scout+result.Pegasus+result.Gryphon,result.N,"normalized");
                    c.eq(result.Wrong,0,"threshold");
                    foreach (key,expected in {Scout=day==100?5000:3000,Pegasus=day==100?3500:4500,Gryphon=day==100?1500:2500,Gold=day==100?2500:3500,Hunter=3000,Elite=5500})
                        c.inRange(result[key],expected-200,expected+200,key);
                }
                F.D.Court.Faction=old;
            });
            T.caseRun(572,"test_572_gates",function(c)
            {
                foreach (day in [29,30,44,45,59,60,64,65,84,85,99,100,150])
                {
                    local sum={Days=day,N=2500,OrcShaman=0,OrcWyvernRider=0,OrcSkyRaider=0,WildWyvern=0,WildWyvernYoung=0,Excess=0};
                    for (local i=0;i<sum.N;++i)
                    {
                        local n=0;
                        foreach (x in FC.airProposals(rng,day,600,counts))
                        {
                            ++sum[x.Key];
                            if (x.Key=="OrcShaman") ++n;
                        }
                        if (n>2) ++sum.Excess;
                    }
                    local high=sum.OrcWyvernRider+sum.OrcSkyRaider, wild=sum.WildWyvern+sum.WildWyvernYoung;
                    c.eq(sum.Excess,0,"shaman cap");
                    c.inRange(sum.OrcShaman,day<45?0:day<60?1820:2820,day<45?0:day<60?2180:3180,"shaman attempts "+day);
                    if (day<30) c.eq(wild,0,"young gate");
                    if (day<65) c.eq(sum.WildWyvern,0,"adult gate");
                    else c.inRange(sum.WildWyvern*100/wild,day<100?22:42,day<100?28:48,"adult chance");
                    if (day<85) c.eq(sum.OrcWyvernRider,0,"rider gate");
                    else c.inRange(sum.OrcWyvernRider*100/high,day<150?32:37,day<150?38:43,"adult rider chance");
                    if (day==100 || day==45 || day==85) T.logPair("attempt_"+day,sum);
                }
                foreach (row in [[14,0],[15,1],[29,1],[30,2],[80,2]])
                {
                    c.eq(FC.orcSupportSlots(9000,row[0],true).Shamans,row[1],"garrison limit "+row[0]);
                    c.eq(FC.orcSupportSlots(9000,row[0],false).Shamans,0,"roamer limit");
                }
                foreach (key in ["OrcRoamers","OrcScouts","patrol"]) c.ok(!FC.orcExpedition(key,null),"no shaman in "+key);
                foreach (key in ["OrcRaiders","GreenskinHorde","expedition"]) c.ok(FC.orcExpedition(key,null),"allowed in "+key);
                local variance={Goblin=10,Noble=0,Orc=0,Zombie=0,Ancient=0,Blood=0}, goth={Dark=0,Sky=0,First=0,Open=0,N=5000};
                for(local i=0;i<goth.N;++i)
                {
                    local q=FC.airProposals(rng,110,600,variance);
                    if (q.len()==0) continue;
                    ++goth.Open;
                    if (q[0].Key=="GoblinSkyHunter") ++goth.First;
                    foreach (k in q) if (k.Key=="GoblinSkyHunter") ++goth.Sky;else ++goth.Dark;
                }
                T.logPair("goblin",goth);
                c.inRange(goth.Sky*100/(goth.Sky+goth.Dark),25,30,"hunter share");
                c.inRange(goth.First*100/goth.Open,32,38,"initial");
                c.inRange(goth.Dark+goth.Sky,38200,39800,"two flights of six attempts at 65 percent");
                c.eq(F.limits(20,100,"court")[1],6,"two normal court flights");
                c.eq(F.limits(20,100,"court","wing_raid")[1],8,"two specialist flights");
                c.eq(F.limits(20,100,"north")[1],5,"noble flight slots");
                c.eq(F.limits(20,100,"north","patrol")[2],11,"combined patrol slots");
                c.eq(F.limits(20,100,"south","patrol")[2],11,"southern patrol slots");
                foreach (type in ["NobleHouse","OrientalCityState","OrientalBandits"])
                {
                    local owner=::World.FactionManager.getFactionOfType(::Const.FactionType[type]);
                    local band=::World.spawnEntity("scripts/entity/world/party",world.getPlayer().getTile().Coords);
                    band.setFaction(owner.getID());
                    c.eq(E.fieldMountRate(band,1.0),type=="OrientalBandits"?1.0:1.5,"field mount rate "+type);
                    band.die();
                }
                c.eq(E.fieldMountRate(::World.EntityManager.getSettlements()[0],1.0),1.0,"settlements keep garrison rates");
            });
            local ticks=FC.getWorldDays, party=null, fac=::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
            T.caseRun(573,"test_573_live_budget",function(c)
            {
                party=fac.spawnEntity(world.getPlayer().getTile(),"rolls",false,null,0);
                FC.getWorldDays=@() 120;
                local list=party.getTroops(),flags=party.getFlags();
                local raw={N=600,Shaman=0,Adult=0,Young=0,Rider=0,Raider=0,Foot=0,CapErrors=0,StrengthErrors=0,Min=99,Max=0};
                for (local i=0;i<raw.N;++i)
                {
                    list.clear();
                    for (local j=0;j<20;++j) list.push({ID=::Const.EntityType.OrcWarrior,Script=Tps.OrcWarrior.Script,Strength=30,Cost=30,Row=0,Variant=0,Name=""});
                    flags.remove("PaleFlightSpawnInjected");flags.set(E.FlagSeed,rng.nextInt(1,2000000000));
                    FC.injectFactionAirSupport(party);
                    local elite=0,n=0,foot=0,str=0;
                    foreach (u in list)
                    {
                        str+=u.Strength;
                        if (FC.isReplaceableFootTroop(u)) { ++foot;continue; }
                        ++n;
                        if (u.Script==Tps.OrcShaman.Script) { ++elite;++raw.Shaman; }
                        if (u.Script==Tps.OrcWyvernRider.Script) { ++elite;++raw.Rider; }
                        if (u.Script==Tps.WildWyvern.Script) { ++elite;++raw.Adult; }
                        if (u.Script==Tps.OrcSkyRaider.Script) ++raw.Raider;
                        if (u.Script==Tps.WildWyvernYoung.Script) ++raw.Young;
                    }
                    if (foot<10 || elite>3 || n>6) ++raw.CapErrors;
                    if (str<510 || str>690) ++raw.StrengthErrors;
                    raw.Foot+=foot;raw.Min=::Math.min(raw.Min,foot);raw.Max=::Math.max(raw.Max,n);
                }
                T.logPair("accepted_600",raw);
                c.eq(raw.CapErrors,0,"group caps");
                c.eq(raw.Shaman,0,"wild formations do not get shamans");
                foreach (size in [14,15,29,30,40])
                {
                    local max=0, violations=0;
                    for(local j=0;j<30;++j)
                    {
                        list.clear();
                        for (local i=0;i<size;++i) list.push({ID=::Const.EntityType.OrcWarrior,Script=Tps.OrcWarrior.Script,Strength=55,Cost=55,Row=0,Variant=0,Name=""});
                        flags.remove("PaleFlightSpawnInjected");
                        flags.set(E.FlagSeed,rng.nextInt(1,2000000000));
                        FC.injectFactionAirSupport(party,j%2?"OrcRaiders":"OrcDefenders",j%2==0);
                        local count=list.filter(@(_,u) u.Script==Tps.OrcShaman.Script).len();
                        max=::Math.max(max,count);
                        if (count>FC.shamanLimit(list.len(),true)) ++violations;
                    }
                    T.logPair("shaman_limit",{size=size,peak=max,violations=violations});
                    c.eq(violations,0,"shaman thresholds");
                    if (size>=30) c.ok(max>0,"large forces can field shamans");
                }
                c.eq(raw.StrengthErrors,0,"strength");
                c.ok(raw.Young>raw.Adult && raw.Raider>raw.Rider && raw.Rider>0,"light majority");
                local mummy={Normal=0,Vampire=0,N=400,Bats=0,Regress=0};
                for (local i=0;i<mummy.N;++i)
                {
                    list.clear();
                    local script=i%2==0?Tps.Vampire.Script:"scripts/entity/tactical/enemies/vampire";
                    for (local j=0;j<6;++j) list.push({ID=0,Script=script,Strength=35,Cost=35,Row=0,Variant=j==0?1:0,Name=""});
                    local champion=list[0];
                    flags.remove("PaleFlightSpawnInjected");flags.set(E.FlagSeed,rng.nextInt(1,2000000000));
                    FC.injectFactionAirSupport(party);
                    local n=list.filter(@(_,u) u.Script==Tps.VampiricBat.Script).len();
                    if (n>0) { if (i%2==0) ++mummy.Normal;else ++mummy.Vampire; }
                    if (n>3 || list.find(champion)==null || list.len()-n<3) ++mummy.Regress;
                    mummy.Bats+=n;
                }
                T.logPair("mummy",mummy);
                c.eq(mummy.Regress,0,"never replace marked");
                c.inRange(mummy.Normal,88,133,"installed alias "+Tps.Vampire.Script);
                c.inRange(mummy.Vampire,88,133,"native script");
            });
            FC.getWorldDays=ticks;
            if (party!=null && !::MSU.isNull(party)) party.die();
            T.caseRun(574,"test_574_marsh",function(c)
            {
                local tt=::Const.World.TerrainType;
                foreach (t in [tt.Forest,tt.SnowyForest,tt.AutumnForest,tt.LeaveForest,tt.Plains,tt.Hills]) c.ok(!FC.rareMarshPack({Type=t},200,1),"non-swamp");
                c.ok(!FC.rareMarshPack({Type=tt.Swamp},59,1) && !FC.rareMarshPack({Type=tt.Swamp},60,9),"rare");
                local tile=null,size=::World.getMapSize();
                for(local x=10;x<size.X-10 && tile==null;++x)
                for(local y=10;y<size.Y-10;++y)
                {
                    local t=::World.getTileSquare(x,y);
                    if(t.Type==tt.Swamp && !t.IsOccupied && !t.HasRoad){tile=t;break;}
                }
                c.ok(FC.rareMarshPack(tile,60,8),"swamp");
                local group=FC.spawnMarshBrood(fac,tile,60);
                c.ok(group!=null,"independent");
                c.eq(group.getTroops().filter(@(_,u) u.Script==Tps.WildGiantSpider.Script).len(),1,"one");
                c.eq(FC.spawnMarshBrood(fac,tile,100),null,"not twice");
                group.die();
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
