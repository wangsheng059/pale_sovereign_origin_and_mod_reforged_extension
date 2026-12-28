local mod = ::Hooks.register("z_tmp_cavalry_test_g81", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g81",{
        Title="Faction world 81", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            local j=F.acceptJob("G4",h),v=D.Events[j.Link], target=F.entity(v.Target);
            world.getPlayer().setPos(target.getPos());
            local gold=w.getMoney();
            F.jobChoice(v,0);
            local b=D.Encounter;
            if (b==null) {T.fail(810,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(811,"test_811_enter",function(c)
                {
                    c.ok(F.actionBattle()==b && b.CostsPaid,"capture mission");
                    local tamer=null,bat=null;
                    foreach(a in ::Tactical.Entities.getAllInstancesAsArray())
                    {
                        if (a.getFlags().has("FH_TaskUnit") && a.getType()==::Const.EntityType.VampiricBat) bat=a;
                        if (tamer==null && a.getFaction()==::Const.Faction.Player && !a.getFlags().has("undead")) tamer=a;
                    }
                    if (bat==null || tamer==null) throw "no real bat or tamer";
                    local flag=bat.getFlags().get("FH_TaskUnit"),items=tamer.getItems(),slot=::Const.ItemSlot.Accessory,acc=items.getItemAtSlot(slot);
                    if (acc!=null) items.unequip(acc);
                    local skills=tamer.getSkills();
                    if (!skills.hasSkill("perk.bgp_necro_grandmaster")) skills.add(::new("scripts/skills/perks/perk_bgp_necro_grandmaster"));
                    local sk=skills.getSkillByID("actives.companions_tame");
                    if (sk==null) {sk=::new("scripts/companions/player/companions_tame");skills.add(sk);}
                    S.Flight.landActor(bat,"reset",null,0);
                    local dst=tamer.getTile();
                    for (local i=0;i<6;++i)
                    {
                        if (!dst.hasNextTile(i) || dst.getNextTile(i).IsOccupiedByActor || !dst.getNextTile(i).IsEmpty) continue;
                        ::Tactical.getNavigator().teleport(bat,dst.getNextTile(i),null,null,false,0.0);
                        break;
                    }
                    bat.setHitpoints(1);
                    tamer.setActionPoints(9);tamer.setFatigue(0);
                    local allow=sk.onVerifyTarget(tamer.getTile(),bat.getTile()), Q=::AC.Acquire, A=::AC.Claims;
                    T.logPair("quest_tame",{ reason=sk.m.acLastReject, eligible=Q.eligible(tamer,bat,"tame"), dest=Q.destination(tamer,"tame"),
                        actor=tamer.ClassName, tamer=Q.canTame(tamer),prot=A.protectedTarget(bat), settled=A.Settled, fresh=A.canStart(bat.getID()),
                        type=::Const.Companions.resolveTameType(bat,tamer),arena=S.Mounts.isArenaMode(), buddy=bat.isAlliedWith(tamer),
                        caster=sk.getContainer().getActor().getID(), weak=sk.getContainer().getActor() instanceof ::WeakTableRef,
                        verified=Q.eligible(sk.getContainer().getActor(),bat.getTile().getEntity(),"tame"), same=bat.getTile().getEntity().getID()==bat.getID(),
                        ally=tamer.isAlliedWith(bat), allowed=allow });
                    c.ok(allow,"target accepted");
                    local pct=::BGP.Tame.calcChancePct,good=false;
                    ::BGP.Tame.calcChancePct=function(actor,victim){return 100.0;};
                    try {good=sk.onUse(tamer,bat.getTile());}
                    catch(err){ ::BGP.Tame.calcChancePct=pct;throw err; }
                    ::BGP.Tame.calcChancePct=pct;
                    c.ok(good && !bat.isAlive(),"real tame");
                    c.ok("CapturedBat" in b && b.CapturedBat==flag && b.CaptureMethod=="tame","receipt");
                    c.ok(items.getItemAtSlot(slot)==null && flag in b.Deaths,"single handover");
                    if (acc!=null) items.equip(acc);
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(812,"test_812_return",function(c)
                    {
                        c.ok(D.Encounter==null && j.State=="success","paid on delivery "+j.State);
                    c.ok("CapturedBat" in b && ("Bat."+b.CapturedBat) in D.History,"bat returned once");
                    c.ok(w.getMoney()>gold && !F.finishEncounter(b,"victory"),"no repeat");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(810,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
