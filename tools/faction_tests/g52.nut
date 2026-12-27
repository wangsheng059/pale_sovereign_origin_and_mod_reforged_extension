local mod = ::Hooks.register("z_tmp_cavalry_test_g52", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g52",{
        Title="Faction world 52", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            local player=world.getPlayer(), n=F.hubs("north")[0], s=F.hubs("south")[0], fm=::World.FactionManager;
            foreach (x in [n,s]) fm.getFaction(x.Owner).setPlayerRelation(85.0);
            T.caseRun(521,"test_521_brood",function(c)
            {
                local j=F.acceptJob("C1",h), v=D.Events[j.Link], current=w.getMoney(), trust=D.Court.Trust;
                local uid=v.Unit, initial=M.unpack(v.Creature);
                c.ok(initial.Mount=="giant_spider" && initial.UID==uid && uid!="","assigned");
                player.setPos(F.entity(v.Target).getPos());
                c.eq(F.jobChoiceBlock(v,2),"","option");
                F.storyChoice(v,2);
                c.eq(j.State,"betray","betrayal");
                c.eq(D.Court.Trust,trust-15,"trust");
                c.eq(D.Rewards[j.UID+".mother"].RewardUID,uid,"same");
                c.eq(j.Final,0,"none");
                c.eq(w.getMoney(),current,"no more");
                c.ok(!F.handoverBrood(j,v,true),"unique");
                c.eq(F.storyChoice(v,2),F.storyGone("C1"),"retired");
            });
            T.caseRun(522,"test_522_tide",function(c)
            {
                D.Day++;
                D.Crises.Live="greenskins";D.Crises.Since <- D.Day-11;
                local members=[];
                for(local i=0;i<32;++i) members.push(F.unit(h,i<2?"spider":i<8?"rider":"skirmisher",i<2?"wild_giant_spider":i<8?"dire_mount_wolf":""));
                local g=F.newParty(h,F.site(h),F.site(n),"tide","地精潮",members), p=F.liveGroup(g.UID);
                local j=F.acceptJob("C4",n), v=D.Events[j.Link];
                c.ok(j!=null && j.Target==p.getID(),"same tide");
                player.setPos(p.getPos());
                c.eq(F.storyChoice(v,0),"","split");
                local b=D.Encounter;
                c.eq(b.OriginalTide,32,"origin");
                c.eq(b.TideGoal,8,"goal");
                c.eq(b.Units.len(),8,"actual split");
                b.Started=true;
                foreach(i,u in b.Units)
                {
                    b.Entered[u.UID] <- i;
                    if (i<5) b.Deaths[u.UID] <- true;
                }
                F.finishEncounter(b,"victory");
                c.eq(p.getTroops().len(),24,"net loss");
                c.eq(j.Award,4800,"full");
                c.eq(j.Final,4200,"tail");
                c.ok(!F.finishEncounter(b,"victory"),"once");
                D.Day+=7;
                j=F.acceptJob("C4",n);
                c.ok(j!=null,"same ongoing threat");
                D.Crises.Pivot=true;
                c.ok(F.expireContracts("pivot"),"scattered");
                c.eq(j.Award,1800,"60 percent");
                c.eq(p.getTroops().len(),24,"no further loss");
                F.endParty(g);
            });
            T.caseRun(523,"test_523_northern",function(c)
            {
                D.Crises.Live="holy";D.Crises.Epoch++;
                local f=fm.getFaction(s.Owner), r=fm.getFaction(n.Owner);
                if (f.m.Allies.find(n.Owner)!=null) f.m.Allies.remove(f.m.Allies.find(n.Owner));
                if (r.m.Allies.find(s.Owner)!=null) r.m.Allies.remove(r.m.Allies.find(s.Owner));
                c.ok(F.jobOpen("C6",s),"eligible");
                c.ok(!F.allied(s,n),"opposing factions");
                local j=F.acceptJob("C6",s);
                c.ok(j!=null,"war");
                local v=D.Events[j.Link];
                c.ok(F.locked(v.Child),"locked");
                F.damageManagedFacility(v.Child,"third");
                c.ok(F.expireContracts(),"early");
                c.eq(j.Award,2160,"half");
                c.ok(!F.locked(v.Child),"released");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
