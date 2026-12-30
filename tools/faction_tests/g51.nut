local mod = ::Hooks.register("z_tmp_cavalry_test_g51", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g51",{
        Title="Faction world 51", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            local fm=::World.FactionManager, ge=fm.getGreaterEvil();
            ge.Phase=::Const.World.GreaterEvilPhase.Live; ge.Type=::Const.World.GreaterEvilType.Greenskins; ge.Strength=100.0;
            F.crisisTick(); D.Crises.Since=D.Day-11;
            F.ensureOverseer();
            local j=F.acceptJob("C2",h,true), v=D.Events[j.Link];
            world.getPlayer().setPos(F.entity(v.Target).getPos());
            local before=::World.getPlayerRoster().getSize(), money=w.getMoney();
            // A fast rider may recover fatigue on its first activation before CombatOnReady.
            // Observe the actual chain debit and any recovery separately.
            local charges={}, recovered={}, add=M.addMountFatigue, recover=M.recoverMountFatigue;
            M.addMountFatigue=function(a,amount)
            {
                local before=M.getMountFatigue(a), delta=add.call(this,a,amount);
                if (amount==25 && a.getFlags().has("FH_FirstRoundGround") && !a.getFlags().has("FH_ChainFatigue"))
                    charges[a.getID()] <- M.getMountFatigue(a)-before;
                return delta;
            };
            M.recoverMountFatigue=function(a)
            {
                local before=M.getMountFatigue(a), result=recover.call(this,a);
                if (a.getID() in charges) recovered[a.getID()] <- before-M.getMountFatigue(a);
                return result;
            };
            F.storyChoice(v,0);
            local b=D.Encounter;
            if (b==null) {T.fail(510,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                M.addMountFatigue=add;
                M.recoverMountFatigue=recover;
                T.caseRun(511,"test_511_enter",function(c)
                {
                    c.ok(F.actionBattle()==b,"attached");
                    c.eq(b.Entered.len(),b.Units.len(),"all entered");
                    c.ok(b.Started && b.CostsPaid,"paid at entry");
                    local n=0;
                    foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
                    {
                        if (!a.getFlags().has("FH_TaskUnit") || !S.Flight.isFlyingRider(a)) continue;
                        n++;
                        c.ok(a.getFlags().has("FH_FirstRoundGround") && !S.Flight.isAirborne(a),"grounded");
                        c.ok(a.getFlags().has("FH_ChainFatigue"),"first round created");
                        local id=a.getID(), rec=id in recovered?recovered[id]:0, paid=id in charges?charges[id]:-1;
                        c.eq(paid,25,"actual chain fatigue on entry");
                        c.ok(M.getMountFatigue(a)+rec>=25,"chain fatigue after normal recovery");
                        T.logPair("chain_fatigue",{paid=paid,recovered=rec,current=M.getMountFatigue(a)});
                    }
                    c.ok(n>=2,"wyvern riders "+n);
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(512,"test_512_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled "+b.Stage+" "+b.Resolution);
                        c.ok(b.UID in D.History,"receipt");
                        c.ok(b.Entered.len()>0 && b.Deaths.len()>=b.Entered.len(),"actual deaths "+b.Deaths.len()+"/"+b.Entered.len());
                        c.eq(D.History[b.UID].Outcome,"victory","result");
                        c.ok(v.Claimed && !F.finishEncounter(b,"victory"),"idempotency");
                        c.eq(j.State,"success","complete");
                        c.eq(w.getMoney()-money,3900,"net");
                        c.ok(D.Crises.Pivot,"pivot");
                        c.ok(("CrisisMilestone."+j.Crisis+".GoblinBetrayal") in D.History,"one milestone");
                        c.ok(!F.atomicGoblinCrisisPivot("coup"),"idempotent");
                        c.eq(::World.getPlayerRoster().getSize(),before+1,"free tamer");
                        local recruit=F.traveller(D.Rewards[j.UID+".tamer"].Person);
                        c.ok(S.isGoblinBrother(recruit) && recruit.getLevel()==3,"level 3");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(510,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
