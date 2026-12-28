local mod = ::Hooks.register("z_tmp_cavalry_test_g35", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g35",{
        Title="Faction world 35", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, h=F.getHub("court"), site=F.site(h), player=::World.State.getPlayer();
            D.Day=120;
            D.Court.Invited=true;
            D.Court.Proof="首领";
            F.signPact();
            F.opinion("payment","test",[55,55]);
            player.setPos(site.getPos());
            W.Assets.addMoney(5000);
            S.changeReserve(55);
            T.caseRun(351,"test_351_tribute",function(c)
            {
                local coins=W.Assets.getMoney(), reserve=S.get("Reserve");
                c.eq(S.retinueLimit(),1,"shared");
                foreach (key in ["wolf","spider","bat"])
                {
                    local d=D.Day, before=h.Balance.Stockpile;
                    c.eq(F.retinueQuote(key,true),"","available");
                    if (!F.tribute("military",key)) throw "could not recruit "+key+" dst="+player.getTile().getDistanceTo(site.getTile())+" fac="+player.getFaction()+" strong="+(::Stronghold.getPlayerFaction()!=null)+" owner="+(W.FactionManager.getFaction(player.getFaction())!=null)+" stock="+h.Balance.Stockpile+" next="+D.Court.NextTribute+" ready="+F.retinueQuote(key,true);
                    c.eq(D.Retinue.len(),1,"one ledger");
                    c.eq(S.getActiveRetinueParties().len(),1,"one used");
                    local party=S.getActiveRetinueParties()[0], id=party.getFlags().get("FH_Retinue"), r=D.Retinue[id];
                    c.eq(party.getTroops().len(),key=="wolf"?8:key=="spider"?7:6,"composition");
                    c.ok(party.isAlliedWithPlayer() && party.isAlliedWith(player),"friendly");
                    foreach (t in party.getTroops()) c.ok(t.FH_Ally && !t.FH_Profile.Boss,"ally");
                    c.ok(h.Balance.Stockpile<before,"paid in stock");
                    c.ok(!F.tribute("poison") && F.hireEscort(key)==null,"no double");
                    for (local i=0;i<7;++i) c.ok(F.upkeepEscort(r,d+i),"paid day");
                    c.eq(W.Assets.getMoney(),coins,"free");
                    c.eq(S.get("Reserve"),reserve,"no corpses");
                    c.ok(!F.upkeepEscort(r,d+7),"expires");
                    c.eq(S.getActiveRetinueParties().len(),0,"freed");
                    c.ok(F.reconcile(h),"ledger");
                    D.Day+=15;
                }
            });
            T.caseRun(352,"test_352_unpaid",function(c)
            {
                local coins=W.Assets.getMoney(), reserve=S.get("Reserve");
                local g=F.hireEscort("wolf");
                if (g==null) throw "hire "+F.retinueQuote("wolf",false);
                local r=D.Retinue[g.UID];
                c.eq(W.Assets.getMoney(),coins-300,"first");
                c.eq(S.get("Reserve"),reserve-1,"one");
                F.upkeepEscort(r,D.Day);
                c.eq(W.Assets.getMoney(),coins-300,"same day");
                F.upkeepEscort(r,++D.Day);
                c.eq(W.Assets.getMoney(),coins-600,"second");
                S.changeReserve(-S.get("Reserve"));
                c.ok(!F.upkeepEscort(r,++D.Day),"unpaid");
                c.eq(S.getActiveRetinueParties().len(),0,"clear unpaid");
                S.changeReserve(15);
                c.eq(S.retinueHireWait(),8,"released on day two");
                c.ok(F.hireEscort("wolf")==null,"unpaid does not bypass cooldown");
                D.Day+=8;
                g=F.hireEscort("wolf");
                c.ok(g!=null,"rehire");
                c.ok(F.breakPact(),"breach");
                c.eq(D.Retinue.len(),0,"clear breach");
                c.ok(F.reconcile(h),"conservation");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
