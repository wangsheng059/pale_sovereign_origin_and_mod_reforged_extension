local mod = ::Hooks.register("z_tmp_cavalry_test_g76", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g76",{
        Title="Faction world 76", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D;
            // check.py injects the exact pre-optimization function from the recorded Git revision.
            local baseline=null;
            T.caseRun(760,"test_760_budget_equivalence",function(c)
            {
                local price=F.priceUnit,chooser=F.chooseRider,rng=null, prices=0;
                local dawn=D.Day, serial=D.Serial, getDays=S.Difficulty.getWorldDays;
                // Price the historical and current templates on the same campaign day.
                S.Difficulty.getWorldDays=@() D.Day;
                local before=0.0,after=0.0,n=0,success=0,thin=0,bPrice=0,aPrice=0;
                local stamp=function(row)
                {
                    if (row==null) return "-";
                    local s=row.Power+"/"+row.Budget+"/"+row.Riders+"/"+row.Air+"/"+row.Changes;
                    foreach (u in row.Members)
                    {
                        s+=" "+u.UID+"="+u.Role+"."+u.Mount+"."+u.Champion+"."+u.PaidAmount+"."+u.PoolID;
                        foreach (key,v in u.Paid) s+=key+v;
                    }
                    foreach (key,v in row.Cost) s+=key+v;
                    return s;
                };
                F.chooseRider=function(h,air,i,strength,day,kind="patrol",other=null)
                {
                    return chooser.call(this,h,air,i,strength,day,kind,rng);
                };
                F.priceUnit=function(h,role,beast="",champion=false,bloodline=false,fixed=false)
                {
                    ++prices;
                    return price.call(this,h,role,beast,champion,bloodline,fixed);
                };
                foreach (kind in ["north","south","court","holy"])
                {
                    local h=F.hubs(kind)[0];
                    foreach (d in [45,65,100,125,170,260,340])
                    foreach (mission in ["patrol","raid","expedition","joint","scout","wing_raid","tide"])
                    {
                        if (mission=="tide" && kind!="court") continue;
                        D.Day=d;
                        local band=F.period(d)[F.missionClass(mission)];
                        foreach (tier in [0,1,3,5])
                        foreach (count in (mission=="tide"?[28,34]:band))
                        {
                            if (count<1) continue;
                            local seed=220031+n*43,share=mission=="joint"?60:100;
                            ++n;
                            rng=M.Enemies.makeRng(seed);
                            D.Serial=serial;
                            prices=0;
                            local t=::clock(), old=baseline.call(F,h,mission,count,tier,share);
                            before+=::clock()-t;
                            bPrice+=prices;
                            local number=D.Serial, draw=rng.nextInt(1,1000000);
                            D.Serial=serial;
                            rng=M.Enemies.makeRng(seed);
                            prices=0;
                            t=::clock();
                            local row=F.specialTemplate(h,mission,count,tier,share);
                            after+=::clock()-t;
                            aPrice+=prices;
                            local same=draw==rng.nextInt(1,1000000) && number==D.Serial && stamp(old)==stamp(row);
                            c.ok(same,"day "+d+" "+kind+" "+mission+" "+count+" tier "+tier);
                            if (row!=null) ++success;
                            else ++thin;
                        }
                    }
                }
                F.chooseRider=chooser;
                F.priceUnit=price;
                D.Serial=serial;
                D.Day=dawn;
                S.Difficulty.getWorldDays=getDays;
                c.ok(thin>0 && success>0 && aPrice<bPrice,"coverage");
                T.logPair("budget",{attempts=n,valid=success,rejected=thin,beforePrice=bPrice,afterPrice=aPrice,
                    beforeMs=(before*1000).tointeger(),afterMs=(after*1000).tointeger()});
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
