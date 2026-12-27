local mod = ::Hooks.register("z_tmp_cavalry_test_g60", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g60",{
        Title="Faction world 60", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            local prep=F.rollHires(), gob=prep.getAll()[0];
            F.signBrother(gob.getFlags().get("FH_OfferID"));
            local player=world.getPlayer(), group=::World.getPlayerRoster(), seats=[gob.getID()];
            local initial=group.getSize(), direct=gob.getHitpoints(), coins=w.getMoney(), reserve=S.get("Reserve");
            player.setPos(F.site(h).getPos());
            foreach (a in group.getAll()) if (!S.isGoblinBrother(a) && seats.len()<3) seats.push(a.getID());
            local old=::World.getTemporaryRoster().getSize();
            F.newContest(h,"cage",seats);
            local b=D.Encounter;
            if (b==null) {T.fail(600,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(601,"test_601_enter",function(c)
                {
                    c.ok(F.actionBattle()==b,"attached");
                    c.eq(b.Entered.len(),b.Units.len(),"all entered");
                    c.ok(b.Started && b.CostsPaid,"paid at entry");
                    local roster=::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player), injured=null;
                    c.eq(roster.len(),3,"squad");
                    c.ok(M.isArenaChargeLocked(),"charge disabled");
                    foreach (a in roster) if (S.isGoblinBrother(a)) injured=a;
                    c.ok(injured!=null && gob.getID()!=injured.getID(),"copied goblin");
                    injured.kill(null,null,::Const.FatalityType.Decapitated,true);
                    c.ok(gob.isAlive() && !gob.isPlacedOnMap(),"original");
                    c.ok(!injured.isAlive() || !injured.isPlacedOnMap(),"withdrawn");
                });
                T.CombatLockEnd=false;
                ts.flee(true);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(602,"test_602_return",function(c)
                    {
                        c.ok(D.Encounter==null,"resolved");
                        c.eq(group.getSize(),initial,"headcount");
                        c.eq(gob.getHitpoints(),direct,"health");
                        c.eq(::World.getTemporaryRoster().getSize(),old,"cleanup");
                        c.eq(S.get("Reserve"),reserve,"reserve");
                        c.eq(w.getMoney(),coins,"no payout");
                        c.eq(D.History[b.UID].Outcome,"loss","loss");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(600,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
