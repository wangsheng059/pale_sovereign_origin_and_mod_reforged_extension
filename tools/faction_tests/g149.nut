local mod = ::Hooks.register("z_tmp_cavalry_test_g149", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g149",{
        Title="Faction world 149", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.caseRun(1490,"test_1490_doctrines",function(c)
            {
                foreach(home in ["north","south","court","holy"])
                {
                    local h=F.hubs(home)[0];
                    foreach(a in h.Children) a.Active=true;
                    foreach(k,v in h.Cap) h.Balance[k]=v;
                    foreach(u in h.Roster) c.ok(u.Role!="scout","no guard scouts");
                    foreach(day in [30,60,100,125,151,201])
                    {
                        F.D.Day=day;
                        foreach(kind in ["patrol","raid","expedition"])
                        {
                            local band=F.period(day)[F.missionClass(kind)], n=band[1];
                            if(!n || (kind=="expedition" && day<=100)) continue;
                            local miss=0, counts=[0,0,0,0], size=0, power=0, air=0;
                            for(local j=0;j<24;++j)
                            {
                                local choice=F.pickLine(h,kind);
                                local q=F.template(h,kind,n,0,100,choice);
                                if(q==null) { ++miss; continue; }
                                ++counts[q.Line];size+=q.Count;power+=q.Power;
                                if(q.Air>0) ++air;
                                c.ok(q.Power<=q.Budget+0.1 && F.quote(h,q.Cost) && q.Count>=band[0],"funded");
                                c.eq(q.Riders,q.Ground+q.Air,"slots");
                                if(q.Pure) c.ok(day>=101 && kind!="patrol" && q.Count==q.Riders,"pure gate");
                            }
                            T.logPair("orders",{home=home,day=day,kind=kind,A=counts[0],B=counts[1],C=counts[2],counterLine=counts[3],miss=miss,size=size,power=power,air=air});
                            c.ok(miss<24,home+kind+day);
                        }
                    }
                }
            });
            T.caseRun(1491,"test_1491_pure",function(c)
            {
                F.D.Day=125;
                local h=F.hubs("holy")[0], d={Index=F.LineID.Pure,Seed=4311};
                foreach(a in h.Children) a.Active=true;
                foreach(k,v in h.Cap) h.Balance[k]=v;
                c.ok(F.pureOpen(h,"raid"),"funded pure raid available");
                foreach(n in [10,14,20])
                {
                    local q=F.template(h,"raid",n,0,100,d);
                    T.logPair("pure_raid",{ask=n,actual=q.Count,pure=q.Pure,ground=q.Ground,air=q.Air,line=q.Line,power=q.Power,budget=q.Budget});
                    c.ok(q!=null && q.Pure && q.Ground+q.Air==n,"no foot soldiers");
                    c.eq(q.Air,(n*30+50)/100,"ratio");
                    foreach(u in q.Members) c.ok(u.Mount=="sanctum_pegasus" || u.Mount=="sanctum_gryphon" || u.Mount=="sanctum_warhorse","paid mounts");
                }
                local north=F.hubs("north")[0], royal=F.template(north,"patrol",16,0,100,d);
                c.ok(royal!=null && royal.Line==2 && royal.Count>=11 && royal.Power<=royal.Budget+0.01,"royal specialist fits the patrol budget");
                h.LastLine <- 2;
                c.ok(!F.pureOpen(h,"raid"),"no consecutive");
                h.LastLine=0;
                F.D.Plans.test <- {State="reserved",Pure=true};
                c.ok(!F.pureOpen(h,"expedition"),"reservation");
                delete F.D.Plans.test;
                h.Balance.SanctumAerie=h.Floor.SanctumAerie;
                local fallback=F.template(h,"raid",14,0,100,d);
                c.ok(fallback!=null && !fallback.Pure && !fallback.Air,"no borrowing");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
