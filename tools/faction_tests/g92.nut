local mod = ::Hooks.register("z_tmp_cavalry_test_g92", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g92",{
        Title="Faction world 92", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, h=F.getHub("court"), court=F.site(h), player=world.getPlayer(), w=W.Assets;
            D.Day=100;D.Court.Invited=true; D.Court.Proof="首领";
            F.signPact();F.opinion("signal","test",[55,55]);
            player.setPos(court.getPos());
            w.addMoney(50000);S.changeReserve(80);
            local stock=function(){ foreach (k,v in h.Cap) F.credit(h,k,v-h.Balance[k]); };
            stock();
            local north=F.hubs("north")[0],keep=F.site(north), debut=null, guard=null;
            T.caseRun(920,"test_920_paid_time",function(c)
            {
                c.eq(S.retinueHireInterval(),10,"minimum");
                c.eq(S.retinueHireTerm(),15,"service");
                c.ok(F.hireEscort("none")==null && S.retinueHireWait()==0,"bad order");
                local money=w.getMoney(), r=S.get("Reserve");
                debut=F.hireEscort("wolf");
                c.ok(debut!=null,"first");
                c.eq(D.Retinue[debut.UID].Until,115,"fifteen days");
                c.eq(W.Flags.getAsInt("PaleNextRetinueHireDay"),110,"first ready");
                c.eq(w.getMoney(),money-300,"one payment");
                c.eq(S.get("Reserve"),r-1,"one reserve");
                c.ok(F.hireEscort("spider")==null,"same day");
                C.capture(keep);
                keep.getFlags().set("PaleConquestPending",true);
                S.conquestChoose(keep,2,"border_keep");
                F.setUpgrade(keep,"death_forge");
                guard=F.sendUndeadPatrol(keep,"death_forge");
                local company=F.entity(guard.ID);
                D.Day=109;
                player.setPos(company.getPos());
                c.ok(!F.activateEscort(company),"cross route blocked");
                c.eq(S.requisitionPatrol(company),S.retinueHireText(),"hotkey refused");
                c.eq(S.retinueHireWait(),1,"one day remaining");
                c.eq(S.getActiveRetinueParties().len(),1,"one active");
                D.Day=110;
                c.eq(S.retinueHireWait(),0,"tenth day");
                c.ok(S.retinueHireStatus().Replaces.getID()==debut.ID,"previous");
                c.ok(F.hireEscort("spider")==null && debut.UID in D.Retinue,"failed distant order keeps old");
                c.ok(F.activateEscort(company),"direct replacement");
                c.ok(!(debut.UID in D.Retinue) && !(debut.UID in D.Parties),"old dismissed");
                c.eq(S.getActiveRetinueParties().len(),1,"one active after swap");
                c.eq(D.Retinue[guard.UID].Until,125,"new term");
                c.eq(S.retinueHireWait(),10,"reset once");
                c.eq(w.getMoney(),money-600,"no extra cash");
                c.ok(F.reconcile(h),"paid roster ledger");
            });
            T.caseRun(921,"test_921_swap_expiry",function(c)
            {
                D.Day=119;
                player.setPos(court.getPos());
                stock();
                c.ok(F.hireEscort("spider")==null,"no other faction bypass");
                D.Day=120;
                local second=F.hireEscort("spider");
                c.ok(second!=null && !(guard.UID in D.Retinue),"swap back");
                local r=D.Retinue[second.UID], old=w.getMoney(),reserve=S.get("Reserve");
                for(local day=120;day<135;++day) { D.Day=day;c.ok(F.upkeepEscort(r,day),"active "+day); }
                c.eq(w.getMoney(),old-14*300,"fourteen renewals");
                c.eq(S.get("Reserve"),reserve-14,"no extra reserve");
                D.Day=135;
                c.ok(!F.upkeepEscort(r,D.Day),"automatic retirement");
                c.eq(w.getMoney(),old-14*300,"no sixteenth day");
                c.eq(S.getActiveRetinueParties().len(),0,"empty");
                stock();
                local next=F.hireEscort("wolf");
                c.ok(next!=null && F.releaseEscort(next.UID),"early return");
                c.eq(S.retinueHireWait(),10,"retains date");
                c.ok(F.hireEscort("wolf")==null,"no recall exploit");
                D.Day=145;
                local finalGroup=F.hireEscort("wolf");
                c.ok(finalGroup!=null,"available");
                F.partyLost(finalGroup,false);
                c.ok(F.hireEscort("wolf")==null && S.retinueHireWait()==10,"destroyed");
                c.ok(F.reconcile(h),"no duplicate");
                T.logPair("hire",{start=100,second=110,third=120,end=135,interval=S.retinueHireInterval(),duration=S.retinueHireTerm()});
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
