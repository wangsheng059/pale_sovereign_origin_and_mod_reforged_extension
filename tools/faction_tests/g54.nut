local mod = ::Hooks.register("z_tmp_cavalry_test_g54", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.tactical_combat_result_screen_onLeavePressed = @(__original) function()
    {
        local ts=this;
        ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){ __original.call(ts); },null);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g54",{
        Title="Faction world 54", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,h=F.getHub("court"),w=::World.Assets,api=::World.Contracts;
            D.Day=160;
            w.addMoney(9000);
            w.addBusinessReputation(2000);
            D.Court.Proof="头目";D.Court.Invited=true;
            F.signPact();
            F.opinion("fixture","trust",[50,10]);
            local hero=F.getHub("holy"), home=F.site(hero), u=[];
            for (local i=0;i<12;++i) u.push(F.unit(hero,i<4?"templar":"hunter",i<4?"sanctum_pegasus":""));
            local g=F.newParty(hero,home,F.site(h),"scout","圣廷飞马斥候",u);
            local p=F.liveGroup(g.UID);p.setDiscovered(true);
            local cost=w.getMoney();
            local v=F.link("Proof",hero,null,p,g);
            v.UID=F.next("column");D.Events[v.UID] <- v;
            T.caseRun(540,"test_540_charge",function(c)
            {
                c.eq(F.trickBlock(p,"scout"),"","can identify");
                c.ok(F.payTrick(p,"scout"),"reveal");
                c.eq(D.Court.Intel["p"+g.ID].Data.Total,12,"troops");
                c.ok(F.payTrick(p,"both"),"joint");
                c.ok(!F.payTrick(p,"saddle"),"shared");
                c.eq(cost-w.getMoney(),2300,"charge");
                D.Court.Ambush.Seed=91;
            });
            local b=F.formBattle(v,0);
            F.takeCompany(b,p,hero.Owner);
            F.assemble(b);
            if (b==null) {T.fail(540,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(541,"test_541_enter",function(c)
                {
                    c.ok(F.actionBattle()==b,"attached");
                    c.eq(b.Entered.len(),b.Units.len(),"all entered");
                    c.ok(b.Started && b.CostsPaid,"paid at entry");
                    local r=D.Court.Ambush, n=0;
                    c.ok(r.Used && r.Applied.len()==12,"all real units "+r.Applied.len());
                    foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
                    {
                        if (!a.getFlags().has("FH_TaskUnit")) continue;
                        c.ok(!F.applyAmbush(a),"only once");
                        if (M.isMounted(a))
                        {
                            local rec=M.getState(a).Record;
                            c.ok(rec.Dur<=rec.DurMax*80/100,"cut straps");
                        }
                        local e=a.getSkills().getSkillByID("effects.goblin_poison");
                        if (e!=null)
                        {
                            c.eq(e.m.TurnsLeft,2,"duration");++n;
                        }
                    }
                    c.ok(n>0,"goblin poison");
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(542,"test_542_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled "+b.Stage+" "+b.Resolution);
                        c.ok(b.UID in D.History,"receipt");
                        c.ok(b.Entered.len()>0 && b.Deaths.len()>=b.Entered.len(),"actual deaths "+b.Deaths.len()+"/"+b.Entered.len());
                        c.eq(D.History[b.UID].Outcome,"victory","result");
                        c.ok(v.Claimed && !F.finishEncounter(b,"victory"),"idempotency");
                        c.ok(!F.returnTrick(),"no refund");
                        D.Day+=16;
                        local t=F.newParty(hero,home,F.site(h),"patrol","圣廷卫队",F.makeFoot(hero,4)), q=F.liveGroup(t.UID);q.setDiscovered(true);
                        local start=w.getMoney();
                        c.ok(F.payTrick(q,"saddle"),"next job");
                        F.endParty(t);
                        c.ok(F.returnTrick() && !F.returnTrick(),"refund once");
                        c.eq(w.getMoney()-start,-300,"75 percent");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(540,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
