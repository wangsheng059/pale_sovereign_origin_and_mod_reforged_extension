local mod = ::Hooks.register("z_tmp_cavalry_test_g164", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g164",{
        Title="Faction world 164", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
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
            local user=world.getPlayer(),s=F.hubs("north")[0], town=F.site(s), donePage=0;
            S.set("IntroPending",0);
            foreach (hub in F.hubs())
            {
                local site=F.site(hub);
                site.setDiscovered(true);
                foreach (a in hub.Children) F.entity(a.ID).setDiscovered(true);
            }
            local near=F.departure(town);
            if (near!=null) user.setPos(near.Pos);
            ::World.getCamera().setPos(town.getPos());
            world.setPause(true);
            local c=T.newChecker();
            D.Court.Dread=94;D.Court.NextForced=165;D.Court.NextTribute=167;
            local a=h.Children[2];
            F.requestProtection(a,"tmp",0);
            D.Locks.tmp <- "test";
            local g=F.commanderRecord(s,s.Roster[0].Role);
            g.Title="铁垒";g.Wins=2;g.Day=154;g.Last="击退战团";g.Fallen="尼尔斯";
            F.report("vengeance",s,town,175,0,"家族大元帅已伏诛。战团为尼尔斯报了仇。","tmp");
            local views=[["news","",""],["order","court","tribute"],["sites","",s.UID],["sites","",s.UID]];
            local display=null;
            display=function(i)
            {
                try
                {
                    if (i>=views.len())
                    {
                        c.eq(donePage,views.len(),"screens visited");
                        F.uiFinish();
                        c.ok(!world.isInputLocked(),"unlock");
                        T.finishCase(1640,"test_1640_ui_roundtrip",c);
                        display=null;
                        done();
                        return;
                    }
                    local entry=views[i],key=entry[0];
                    if (i==3)
                    {
                        C.capture(town); town.getFlags().set("ConquestRole","border_keep");
                        F.capitalDay(town,150); F.capitalDay(town,160);
                    }
                    if (key!="map")
                    {
                        if (F.Window==null && !F.openPanel(null,key,"",entry[1])) throw "open "+key;
                        else
                        {
                            F.windowPage(key,F.tabLabel(key),entry[1],entry[2]);
                            F.uiPush("openFactionMap",F.displayWindow());
                        }
                        c.eq(F.Window.Page,key,"page");
                        c.ok(world.isInputLocked(),"locked");
                    }
                    else
                    {
                        foreach (hub in F.hubs("north"))
                        {
                            local site=F.site(hub);
                            c.eq(site.getLabel("name").Text,hub.Name,"label");
                            ::logInfo("[CapitalLabel] "+site.getName()+" "+F.siteIcon(hub));
                        }
                    }
                    ++donePage;
                    ::Time.scheduleEvent(::TimeUnit.Real,500,function(page)
                    {
                        T.logPair("screen_capture",{page=page});
                        ::Time.scheduleEvent(::TimeUnit.Real,2200,display,i+1);
                    },i==3?"trader":key);
                }
                catch (e)
                {
                    c.ok(false,"view "+e);
                    F.uiFinish();
                    T.finishCase(1640,"test_1640_ui_roundtrip",c);
                    display=null;
                    done();
                }
            };
            ::Time.scheduleEvent(::TimeUnit.Real,800,display,0);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
