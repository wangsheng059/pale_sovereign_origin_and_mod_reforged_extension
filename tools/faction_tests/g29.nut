local mod = ::Hooks.register("z_tmp_cavalry_test_g29", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g29",{
        Title="Faction world 29", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, orig=D.Day, north=F.hubs("north")[0], south=F.hubs("south")[0], court=F.getHub("court"), holy=F.getHub("holy");
            T.caseRun(291,"test_291_clock",function(c)
            {
                local steps=[[1,5,8,0],[31,7,11,10],[61,9,14,15],[101,11,16,20],[151,13,18,25],[201,14,20,30],[301,15,22,30]];
                foreach (r in steps)
                {
                    local p=F.period(r[0]);
                    c.eq(p[1][0],r[1],"min");
                    c.eq(p[1][1],r[2],"max");
                    c.eq(p[5][1],r[3],"air");
                    foreach (h in [north,south,court,holy])
                    {
                        if (h==null) continue;
                        D.Day=r[0];
                        local rows=F.template(h,"patrol",p[1][0]);
                        if (h.Kind=="north" && p[1][0]*2>F.FieldCaps.north[0][0])
                        {
                            c.ok(rows==null,"mandatory defer: minimum exceeds unboosted armory");
                            continue;
                        }
                        c.ok(rows!=null,"formation "+h.Kind+" day="+D.Day);
                        if (rows==null) continue;
                        local limits=F.limits(rows.Count,D.Day,h.Kind);
                        c.ok(rows.Air<=limits[1] && rows.Ground<=limits[0] && rows.Riders<=limits[2],"ratio");
                        c.ok(F.quote(h,rows.Cost),"covered");
                    }
                }
                D.Day=orig;
            });
            T.caseRun(292,"test_292_intercept",function(c)
            {
                D.Day=109;
                local t=F.localDestination(court);
                c.ok(t!=null,"destination");
                local initial=court.Balance.Stockpile, plan=F.buildOperation(court,"patrol",t);
                c.ok(plan!=null,"held");
                if (plan==null) return;
                local fee=plan.Holds.court.Cost.Stockpile;
                c.eq(court.Balance.Stockpile,initial,"hold not paid");
                local g=F.launchPlan(plan);
                c.ok(g!=null,"launched");
                if (g==null) return;
                c.eq(court.Balance.Stockpile,initial-fee,"charge");
                local p=F.entity(g.ID);
                c.eq(p.getTroops().len(),g.Members.len(),"party");
                c.ok(F.reconcile(court),"reconcile");
                F.goHome(g,p);
                F.settleParty(court,g,p);
                c.ok(!(g.UID in D.Parties),"return");
                c.ok(F.reconcile(court),"balanced");
                D.Day=orig;
            });
            T.caseRun(293,"test_293_power",function(c)
            {
                local a=F.battleList(north), b=F.battleList(court);
                local env={Ground="forest",Night=true};
                local r=F.offscreen("test",a,b,env,1.4,6,true,8341);
                c.ok(r.DefenseScore>0 && r.AttackScore>0,"actual power");
                c.ok(r.DefenseLoss.len()>0 && r.AttackLoss.len()>0,"casualties");
                foreach (u in b) if (u.Boss) c.ok(r.DefenseLoss.find(u.UID)==null,"protected");
                local r2=F.offscreen("test",a,b,env,1.4,6,true,123);
                c.eq(r.Seed,r2.Seed,"same roll");
                c.ok(!F.commitLoss(r,a,b,true),"cancelled");
                c.eq(F.guardCount(north),36,"no double");
                local q=F.offscreen("test.2",a,b,env,1.4,6,true,8341);
                c.eq(q.AttackLoss.len(),r.AttackLoss.len(),"deterministic");
                c.ok(F.commitLoss(q,a,b),"commit");
                c.ok(!F.commitLoss(q,a,b),"once");
                c.eq(F.guardCount(north),36-q.AttackLoss.len(),"slot losses");
                local empty=F.offscreen("zero",[],b,env);
                c.ok(!empty.AttackerWins,"zero");
            });
            T.caseRun(294,"test_294_counter",function(c)
            {
                local sample=F.takeSample();
                c.ok(sample!=null,"observe active formation");
                sample.Ratios={air=95,heavy=75,ranged=85,undead=60,giant=50,spirit=0};
                sample.Seen=121; sample.Ready=136;
                D.Day=121;
                c.ok(F.observe(north,sample),"received");
                c.ok(!F.observe(north,sample),"cooldown");
                c.eq(F.counterChoices(north,131).len(),0,"production");
                c.eq(F.counterChoices(north,136).len(),1,"first");
                c.eq(F.counterChoices(north,151).len(),2,"second");
                c.eq(F.counterChoices(north,152).len(),0,"expired");
                c.eq(F.crisisDebits(100.0,8,4.0),4.0,"difference");
                c.eq(F.crisisDebits(100.0,8,10.0),0.0,"no reversal");
                D.Day=orig;
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
