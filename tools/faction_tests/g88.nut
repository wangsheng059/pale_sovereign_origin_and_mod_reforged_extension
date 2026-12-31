local mod = ::Hooks.register("z_tmp_cavalry_test_g88", "1.0.0", "Faction live map");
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
    // Native victory events depend on event_manager.update after the return to the world.
    local install=T.installSuiteRunner;
    T.installSuiteRunner=function(m,cfg) { cfg.SuppressAutoEvents <- false; install.call(this,m,cfg); };
    T.registerGroup(mod,"g88",{
        Title="Faction world 88", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.hubs("north")[0], site=F.site(h), b=h, epoch=h.Epoch, w=::World.Assets;
            local player=world.getPlayer(), ev=null, req=null, battle=null, before=w.getMoralReputation();
            D.Day=160;
            S.syncCrusaderAlliances();
            foreach (hub in F.hubs("north"))
                if (S.findNearbyCrusaderCampForTown(F.site(hub))!=null && F.allied(F.getHub("holy"),hub))
                { h=hub; site=F.site(h); b=h; epoch=h.Epoch; break; }
            world.setPause(true);
            site.setDiscovered(true);
            player.setPos(site.getPos());
            ::World.getCamera().setPos(site.getPos());
            local holy=F.getHub("holy"), source=F.site(holy), paid=[], external=null;
            T.caseRun(880,"test_880_register_watch",function(c)
            {
                local created=0;
                if (S.findNearbyCrusaderCampForTown(site)==null)
                {
                    local spot=F.departure(site);
                    local camp=::World.spawnLocation("scripts/entity/world/locations/pale_crusader_outpost_location",spot.Coords);
                    camp.setFaction(holy.Owner);
                    created=1;
                }
                T.logPair("outpost",{created=created,allied=F.allied(holy,h)?1:0});
                c.ok(S.findNearbyCrusaderCampForTown(site)!=null,"outpost");
                c.ok(F.allied(holy,h),"allied");
                foreach (role in ["hunter","monk","monk","priest","penitent","penitent"]) paid.push(F.unit(holy,role));
                local funds=F.listCost(paid,holy), old=holy.Balance.Zeal;
                c.ok(F.debit(holy,"guard.watch",funds),"one debit");
                external=F.newParty(holy,source,site,"patrol","圣廷联防队",paid);
                local company=F.entity(external.ID);
                company.setPos(F.departure(site).Pos);
                c.ok(F.stationWatch(holy,external,company,h),"stationed");
                c.ok(F.citadelWatch(h)==external,"stored");
                local report=F.assaultPreview(h);
                for (local i=0;i<8;++i) c.eq(F.assaultPreview(h),report,"stable");
                c.ok(report.find("圣廷外援 6 人")!=null,"separate preview");
                c.eq(holy.Balance.Zeal,old-funds.Zeal,"one charge");
                c.eq(F.guardCount(h),36,"base only");
                D.Rifts["f"+h.Original] <- {Until=D.Day+25};
                c.ok(F.citadelWatch(h)==null,"rupture");
                delete D.Rifts["f"+h.Original];
            });
            local function start()
            {
                if (!C.openSite(site,false)) return false;
                ev=::World.Events.m.ActiveEvent;
                req=ev.m.Request;
                if (req==null) return false;
                local attempts=0, check=null;
                check=function(_)
                {
                    ++attempts;
                    local dialog=world.m.EventScreen;
                    if (dialog.isVisible() && !dialog.isAnimating())
                    {
                        dialog.onButtonPressed(0);
                        return;
                    }
                    if (attempts>=90) { T.fail(880,"dialog","not visible");done();return; }
                    ::Time.scheduleEvent(::TimeUnit.Real,120,check,null);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,580,check,null);
                return true;
            }
            if (b==null) {T.fail(880,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                local whenPlayer=null, tries=0;
                whenPlayer=function(_)
                {
                    local a=::Tactical.TurnSequenceBar.getActiveEntity();
                    if (++tries<100 && (a==null || !a.isAlliedWithPlayer()))
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real,160,whenPlayer,null);
                        return;
                    }
                    ::Time.scheduleEvent(::TimeUnit.Real,650,function(tag)
                    {
                T.caseRun(881,"test_881_enter",function(c)
                {
                    battle=F.Active;
                    c.ok(battle!=null && battle.Started && battle.Hub==h.UID && battle.PlanA,"wave battle");
                    c.eq(battle.Kind,"assault","type");
                    c.eq(battle.Enlisted.len(),42,"enlisted");
                    c.eq(battle.Outcomes.len(),42,"all defenders at deployment");
                    c.eq(battle.PendingWaves.len(),0,"no pending garrison");
                    c.ok(C.Battle==req && req.State=="active","committed");
                    c.eq(w.getMoralReputation(),before-5,"single war cost");
                    local startRound=::Time.getRound();
                    c.eq(F.beginWave(battle,1,false),0,"not yet");
                    local added=F.beginWave(battle,2,false);
                    c.eq(added,0,"no second spawn");
                    c.eq(F.beginWave(battle,2,true),0,"once per round");
                    c.eq(battle.Waiting.len()+battle.PendingWaves.len()+battle.Deferred.len(),0,"exhausted");
                    local seen={}, n=0, sky=0;
                    foreach (unit,row in battle.Outcomes)
                    {
                        c.ok(!(row.ActorID in seen),"unique soldier");
                        seen[row.ActorID] <- true;
                        local a=battle.Actors[unit].get();
                        c.ok(a!=null && a.isPlacedOnMap() && a.getFlags().get("FH_UnitUID")==unit,"approved");
                        if (row.Boss) { ++n; c.ok(!M.isMounted(a) || M.getState(a).Record.Champ,"fixed mounted boss bloodline"); }
                        if (S.Flight.isFlyingMount(row.Mount)) ++sky;
                    }
                    c.eq(n,2,"all bosses");
                    T.logPair("strongpoint", {kind=h.Kind, total=seen.len(), joined=added, sky=sky, bosses=n, initial=startRound});
                });
                ::Time.scheduleEvent(::TimeUnit.Real,1050,function(more){ T.finishCombatAndContinue(ts); },null);
                    },null);
                };
                whenPlayer(null);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,1400,function(_)
                {
                    T.caseRun(882,"test_882_return",function(c)
                    {
                        c.ok(F.Active==null && battle.Exchanged && battle.Completed,"reconciled");
                        c.ok(battle.UID in D.History,"ledger");
                        local receipt=D.History[battle.UID];
                        c.ok(receipt.Valid && receipt.Outcome=="victory","victory "+receipt.Outcome);
                        c.eq(receipt.Dead.len(),42,"casualties");
                        c.eq(receipt.Entered.len(),42,"all served");
                        c.eq(receipt.Absent.len(),0,"all appeared");
                        c.eq(receipt.Bosses.len(),2,"all killed");
                        local assets=0, jades=0, prizes=D.Rewards.len();
                        foreach (k,v in D.Rewards) {
                            if (k.find("FirstLoot.")==0 && v.Kind=="asset") ++assets;
                            if (k.find("FirstJade.")==0) ++jades;
                        }
                        c.ok(C.Battle==null && req.State=="closed" && req.Receipt==receipt && receipt.Captured,"event capture");
                        c.ok(C.isOwnedByPlayer(site) && h.Frozen && h.Owner!=h.Original && h.Epoch==epoch+1,"capital");
                        c.eq(assets,2,"distinct weapons");
                        c.ok(!(external.UID in D.Parties),"no second copy on map");
                        c.ok(F.reconcile(holy),"source reconciled");
                        foreach (u in paid) c.ok(!u.Alive,"paid member dead");
                        c.eq(jades,S.isActive()?2:0,"origin loot");
                        c.ok(C.resolveEvent(ev,true)==receipt,"re-enter");
                        c.eq(h.Epoch,epoch+1,"single transfer");
                        c.eq(D.Rewards.len(),prizes,"no duplicate");
                        T.logPair("strongpoint_result",{kind=h.Kind, rewards=prizes, ledger=receipt.Dead.len(), route=h.Route});
                    });
                    done();
                },null);
            };
            if (!(start())) {T.fail(880,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
