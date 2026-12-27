local mod = ::Hooks.register("z_tmp_cavalry_test_g45", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g45",{
        Title="Faction world 45", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, h=F.getHub("court"), n=F.hubs("north")[0], s=F.hubs("south")[0], player=W.State.getPlayer(), w=W.Assets;
            local fire=function(v){ v.UID=F.next("case"); v.Seed=734; D.Events[v.UID] <- v; return v; };
            D.Day=90;
            W.Assets.addBusinessReputation(2000);
            W.Assets.addMoney(7000);
            S.changeReserve(55);
            T.caseRun(451,"test_451_choices",function(c)
            {
                local v=fire(F.link("E1",h)), before=S.get("Reserve");
                c.ok(F.storyChoice(v,1)!="","decline");
                c.eq(S.get("Reserve"),before+5,"reserve");
                F.storyChoice(v,1);
                c.eq(S.get("Reserve"),before+5,"once");
                c.eq(D.Court.RefuseUntil,D.Day+20,"refuse");
                D.Day+=21;
                v=fire(F.link("E1",h)); F.storyChoice(v,0);
                c.ok(D.Court.Invited,"invited");
                D.Court.Proof="头目";
                c.ok(F.signPact(),"accepted");
                F.opinion("quest","dangerous");
                local bro=F.rollHires().getAll()[0];
                c.ok(F.signBrother(bro.getFlags().get("FH_OfferID")),"recruit");
                local wrong=fire(F.link("E3"));
                before=S.get("Reserve");
                c.eq(F.storyChoice(wrong,1),F.storyGone("E3"),"left");
                c.eq(S.get("Reserve"),before,"no charge");
                foreach (i in [0,1,2])
                {
                    v=fire(F.link("E3")); v.Person=bro.getID();
                    c.eq(F.storyBlock(v,i),"","choice");
                    c.ok(F.storyChoice(v,i)!="" && v.Claimed,"played "+i);
                }
                c.eq(S.get("Reserve"),before-2,"oil");
                c.ok(D.Court.Oil && D.Court.Discipline,"discipline");
                c.eq(bro.getFlags().getAsInt("FH_BruiseUntil"),D.Day+2,"bruise");
            });
            T.caseRun(452,"test_452_towers",function(c)
            {
                local a=F.child(n,0), v=fire(F.link("E5",n,a));
                c.eq(F.storyBlock(v,0),"hidden","living defense");
                c.eq(F.storyBlock(v,1),"","night raid");
                c.ok(F.prepareAction(v,1),"three parties");
                local b=D.Encounter, p=F.encounterProps(b);
                c.ok(p!=null && p.FH_ThreeWay && p.Entities.len()>0,"actual teams");
                c.eq(b.Sides.len(),2,"rivals");
                c.ok(!F.locked(a.UID,v.UID) && F.locked(a.UID,"other"),"reservation");
                c.ok(F.finishEncounter(b,"void"),"cancel");
                c.ok(!F.locked(a.UID) && a.Active && F.reconcile(n),"unused");
                v=fire(F.link("E5",n,a));
                F.damageManagedFacility(a.UID,"other");
                c.eq(F.storyChoice(v,1),F.storyGone("E5"),"ruin");
                c.ok(!("FirstRaidWreck."+n.UID+"."+a.Slot in D.Rewards),"no raid reward");
                local south=F.child(s,0);
                v=fire(F.link("E8",s,south));
                local cost=w.getMoney();
                c.eq(F.storyBlock(v,1),"","southern");
                F.storyChoice(v,1);
                c.eq(w.getMoney(),cost-450,"coin");
                v=fire(F.link("E9",s));
                F.storyChoice(v,0);
                c.eq(w.getMoney(),cost-1350,"trade");
                c.eq(s.NightTrade,s.Epoch,"merchant");
                v=fire(F.link("E9",s)); v.HomeEpoch+=1;
                c.eq(F.storyChoice(v,1),F.storyGone("E9"),"stale");
            });
            T.caseRun(453,"test_453_war",function(c)
            {
                D.Crises.Live="holy";
                local v=fire(F.link("E11",n));
                F.stamp(v,"Rival",s);
                c.ok(F.isCurrentStory(v),"current war");
                local money=w.getMoney();
                F.storyChoice(v,1);
                c.eq(w.getMoney(),money+1200,"south price");
                v=fire(F.link("E11",n)); F.stamp(v,"Rival",s);
                D.Crises.Epoch+=1;
                c.eq(F.storyChoice(v,0),F.storyGone("E11"),"no longer live");
                D.Crises.Live="undead";
                v=F.beginStory("E12");
                c.ok(v!=null && F.prepareAction(v,0),"remnants");
                local b=D.Encounter, p=F.encounterProps(b);
                c.ok(p!=null && b.Percent==65 && b.Armor==65 && p.FH_ThreeWay,"depleted");
                F.finishEncounter(b,"void");
                v=F.beginStory("E12"); F.storyChoice(v,1);
                c.eq(w.getMoney(),money+1650,"sweep");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
