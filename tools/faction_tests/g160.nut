local mod = ::Hooks.register("z_tmp_cavalry_test_g160", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g160",{
        Title="Faction world 160", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local n=F.hubs("north")[0], h=F.getHub("court"), day=F.D.Day, s=F.hubs("south");
            T.caseRun(1600,"test_1600_region",function(c)
            {
                foreach (a in [n,h])
                {
                    F.regionalLoss(a,F.site(a));
                    c.ok("Strays" in a,"spawn "+a.Kind);
                    if ("Strays" in a)
                    {
                        local id=a.Strays.ID;
                        F.regionalLoss(a,F.site(a));
                        c.eq(id,a.Strays.ID,"once");
                        c.eq(F.entity(id).getTroops().len(),a==n?8:5,"count");
                    }
                }
                F.regionDay(day+10);
                c.ok(!("Strays" in n) && !("Strays" in h),"cleanup");
                local k=F.getHub("holy");
                if (k!=null)
                {
                    F.regionalLoss(k,F.site(k));
                    local found=false;
                    foreach(a in F.hubs("north")) if ("RefugeUntil" in a) found=true;
                    c.ok(found,"refuge");
                    F.regionDay(day+20);
                    foreach(a in F.hubs("north")) c.ok(!("RefugeUntil" in a),"cleanup");
                }
                local x=s[1], pre=F.goodInfo(x,"war_lance").Price;
                x.ShortageUntil <- day+15;
                c.eq(F.goodInfo(x,"war_lance").Price,(pre*110+99)/100,"shortage");
                F.D.Day=day+15;
                c.eq(F.goodInfo(x,"war_lance").Price,pre,"prices recovered");
            });
            T.caseRun(1601,"test_1601_rearm",function(c)
            {
                local u=n.Roster[0], pool=F.beastPool(n,u.Mount), initial=n.Balance[pool];
                u.LastHit=day; u.Durability=0;
                c.ok(!F.rearmBoss(n,u,day+4) && F.rearmBoss(n,u,day+5),"restock");
                c.ok(n.Balance[pool]<initial && u.Durability==1000 && !F.rearmBoss(n,u,day+6),"debit");
                F.D.Day=160;
                local party=[F.unit(n,"heavy","",true),F.unit(n,"scout","pegasus")];
                c.ok(F.scoutCommand(n,party,9999,1),"assign");
                c.ok(party[1].Champion && !party[0].Champion,"single");
            });
            T.caseRun(1602,"test_1602_capital",function(c)
            {
                local loc=F.site(n), f=loc.getFlags(), w=::World.Assets;
                F.D.Day=day;
                C.capture(loc);
                f.set("ConquestRole","border_keep");
                world.getPlayer().setPos(loc.getPos());
                local allies=[];
                F.capitalDay(loc,day);
                F.capitalGuard(loc,allies);
                c.ok(allies.len()==0,"stabilizing");
                F.D.Day+=10;
                F.capitalDay(loc,day+10);
                F.capitalGuard(loc,allies);
                c.eq(allies.len(),2,"guard");
                local expiry=f.getAsInt("FH_TraderUntil"), money=w.getMoney();
                c.eq(expiry,day+14,"visit");
                c.ok(F.capitalTrade(n,loc,expiry) && !F.capitalTrade(n,loc,expiry),"trade once");
                c.eq(w.getMoney(),money-350,"paid");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
