local mod = ::Hooks.register("z_tmp_cavalry_test_g49", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g49",{
        Title="Faction world 49", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,n=F.hubs("north")[0], s=F.hubs("south")[0], w=::World.Assets,api=::World.Contracts, fm=::World.FactionManager;
            D.Day=160; w.addMoney(9000);
            foreach (hub in [n,s]) fm.getFaction(hub.Owner).setPlayerRelation(85.0);
            T.caseRun(491,"test_491_gate",function(c)
            {
                c.ok(F.tolerates(n),"house");
                local j=F.acceptJob("C3",n);
                c.ok(j!=null,"cart");
                local v=D.Events[j.Link], sh=D.Shipments[v.Cargo];
                c.ok(F.shipInMotion(v),"in transit");
                c.eq(F.jobState(j,v),"","valid");
                c.ok(F.damageManagedFacility(v.Child,"third"),"tower gone");
                c.eq(F.jobState(j,v),"","exception");
                local old=n.Balance.SkyAeriePool, m=w.getMoney();
                j.Progress=1; j.Dispatched=true;
                c.ok(F.resolveShipment(sh,"delivered"),"to gate");
                c.eq(w.getMoney()-m,2304,"final"); c.ok(sh.Gate,"gate");
                c.eq(n.Balance.SkyAeriePool,old,"no flight credit");
                c.eq(j.State,"success","receipt"); c.ok(!F.resolveShipment(sh,"delivered"),"once");
                foreach (i in sh.Items) c.eq(i.Receipt,i.PoolID=="Armory"?"delivered":"returned",i.PoolID);
            });
            T.caseRun(492,"test_492_bandit",function(c)
            {
                c.ok(F.tolerates(s),"city");
                local fac=F.factionOf(["OrientalBandits","Bandits"]), other=F.hubs("south")[1];
                F.credit(s,"AlchemyPowder",100);
                local sh=F.sendCargo(s,other,{AlchemyPowder=80,SpiceGold=8},"硫磺车");
                c.ok(sh!=null,"transport");
                local tile=F.questPlot(F.site(s),"C5");
                local band=F.questParty(tile,fac,"游牧盗匪",[["NomadOutlaw",4]],"figure_orc_04","raid");
                c.ok(band!=null,"bandit");
                D.Parties[sh.PartyUID].Captor <- band.getID();
                F.partyLost(D.Parties[sh.PartyUID]);
                c.eq(sh.State,"captured","lost");
                local cid=sh.CapturedCargoID;
                c.ok("Bandit" in D.Captured[cid],"bound");
                c.ok(!F.seizePowder(sh,band),"no duplicate");
                local m=w.getMoney(), j=F.acceptJob("C5",s);
                c.ok(j!=null,"tracker");
                band.die();
                c.ok(F.expireContracts(),"third party");
                c.eq(w.getMoney()-m,1560,"50 percent");
                c.eq(D.Captured[cid].Outcome,"salvaged","one right");
                c.ok(!F.expireContracts() && F.jobActive()==null,"clear");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
