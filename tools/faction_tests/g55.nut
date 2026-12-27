local mod = ::Hooks.register("z_tmp_cavalry_test_g55", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g55",{
        Title="Faction world 55", Kind="world", Scenario="scenario.early_access", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,n=F.hubs("north")[0], s=F.hubs("south")[0], w=::World.Assets,api=::World.Contracts, fm=::World.FactionManager;
            D.Day=160; w.addMoney(9000);
            foreach (hub in [n,s]) fm.getFaction(hub.Owner).setPlayerRelation(85.0);
            local player=world.getPlayer();
            local task=function()
            {
                D.Day+=8;
                local j=F.acceptJob("C3",n), v=D.Events[j.Link];
                player.setPos(F.entity(j.Target).getPos());
                local issuer=fm.getFaction(n.Owner),rival=fm.getFaction(v.RivalOwner);
                foreach (pair in [[issuer,v.RivalOwner],[rival,n.Owner]])
                {
                    local a=pair[0].m.Allies,i=a.find(pair[1]);if(i!=null)a.remove(i);
                }
                local m=api.getActiveContract(), state=F.bidScene(m);
                if (state==null) throw "expected permitted caravan";
                for(local i=0;i<100;++i)
                {
                    m.m.Flags.remove("FH_BidRoll");
                    if(F.offerBid(m,state)) break;
                }
                return [m,j,v,F.biddingLink()];
            };
            T.caseRun(551,"test_551_honor",function(c)
            {
                local a=task(),m=a[0],j=a[1],v=a[2],b=a[3],coins=w.getMoney();
                c.ok(b!=null && F.beginStory("C10")==b,"one bid");
                c.eq(b.Person,m.getID(),"parent");
                c.ok(F.storyChoice(b,0)!="","decline");
                c.ok(j.Honor && !j.Ambush && api.getActiveContract()==m,"in place");
                c.eq(F.wage(j),3312,"115 percent");
                c.eq(F.storyChoice(b,1),F.storyGone("C10"),"no replay");
                j.Progress=1;
                c.ok(F.resolveShipment(D.Shipments[v.Cargo],"delivered"),"gate");
                c.eq(w.getMoney()-coins,2736,"tail");
                c.ok(F.biddingLink()==null,"retired");
            });
            T.caseRun(552,"test_552_betray",function(c)
            {
                local a=task(),m=a[0],j=a[1],v=a[2],b=a[3],coins=w.getMoney();
                c.ok(b!=null && F.validBid(b),"bid");
                F.storyChoice(b,1);
                c.eq(w.getMoney()-coins,1800,"fixed");
                c.ok(api.getActiveContract()==null && j.State=="betray","closed");
                c.eq(j.Final,0,"no final");
                c.ok(!F.resolveShipment(D.Shipments[v.Cargo],"delivered"),"cannot double");
                c.eq(F.storyChoice(b,0),F.storyGone("C10"),"closed permanently");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
