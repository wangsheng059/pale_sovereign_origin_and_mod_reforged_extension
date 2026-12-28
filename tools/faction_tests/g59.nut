local mod = ::Hooks.register("z_tmp_cavalry_test_g59", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g59",{
        Title="Faction world 59", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, team=::World.getPlayerRoster(), w=::World.Assets, gold=w.getMoney(), before=S.get("Reserve");
            D.Day=150; F.selectHost();
            local h=F.getHub(D.Tourney.Host);
            ::World.FactionManager.getFaction(h.Owner).setPlayerRelation(85.0);
            world.getPlayer().setPos(F.site(h).getPos());
            local hero=S.spawnBrother("militia_background",["weapons/arming_sword","armor/linen_tunic"],5,false);
            M.bind(hero,M.newRecord("warhorse", { SkipTraits = true }));
            hero.setHitpointsPct(0.68);
            local item=hero.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            local luck=hero.getHitpoints(),xp=hero.getXP(), n=team.getSize(), current=::World.getTemporaryRoster().getSize();
            local condition=item.getCondition(), record=M.pack(M.getBoundRecord(hero));
            local old=h.Balance.WarhorsePool;
            F.newContest(h,"duel",[hero.getID()]);
            local b=D.Encounter;
            if (b==null) {T.fail(590,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(591,"test_591_enter",function(c)
                {
                    c.ok(F.actionBattle()==b,"attached");
                    c.eq(b.Entered.len(),b.Units.len(),"all entered");
                    c.ok(b.Started && b.CostsPaid,"paid at entry");
                    c.ok(M.isArenaChargeLocked(),"round one");
                    local roster=::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
                    c.eq(roster.len(),1,"one");
                    local a=roster[0];
                    c.ok(a.getID()!=hero.getID() && !hero.isPlacedOnMap(),"separate");
                    c.eq(a.getName(),hero.getName(),"identity");
                    c.eq(a.getHitpoints(),luck,"real wounds");
                    c.ok(M.isMounted(a),"mount");
                    a.setHitpoints(3);
                    a.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand).setCondition(4);
                    M.getState(a).Record.Dur=1;
                    c.ok(!S.changeReserve(30),"no farming");
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(592,"test_592_return",function(c)
                    {
                        c.ok(D.Encounter==null && D.History[b.UID].Outcome=="victory","receipt "+b.Stage+" "+b.Resolution);
                        c.eq(w.getMoney()-gold,600,"fixed payment");
                        c.eq(S.get("Reserve"),before,"reserve");
                        c.eq(team.getSize(),n,"team");
                        c.eq(::World.getTemporaryRoster().getSize(),current,"temp");
                        c.eq(D.Tourney.Marks,1,"ticket");
                        c.eq(hero.getHitpoints(),luck,"injury");
                        c.eq(hero.getXP(),xp,"xp");
                        c.eq(M.pack(M.getBoundRecord(hero)),record,"exact record");
                        c.eq(item.getCondition(),condition,"condition");
                        c.eq(h.Balance.WarhorsePool,old,"no army fees");
                        c.ok(!F.newContest(h,"duel",[hero.getID()]),"one prize");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(590,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
