local mod = ::Hooks.register("z_tmp_cavalry_test_g66", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g66",{
        Title="Faction world 66", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, st=world, w=::World.Assets, h=F.hubs("north")[0], s=F.site(h),player=world.getPlayer();
            player.setPos(s.getPos());
            s.setDiscovered(true);
            S.changeReserve(8);
            T.caseRun(660,"test_660_military_ui_transactions",function(c)
            {
                local flag=st.m.IsGamePaused, speed=::World.getSpeedMult(), locked=st.isInputLocked();
                c.ok(F.windowReady(),"eligible");
                c.ok(F.uiKey("open_faction_intel")=="未绑定 · 可点击","no binding by default");
                // Own map art is packed at its final size. Native bodies keep the 1.5 scale, and both are used from two tiles away.
                foreach (h in F.hubs()) if (F.isLocation(h) && F.site(h)!=null)
                {
                    local site=F.site(h), body=site.getSprite("body");
                    c.ok(body.Scale==(body.getBrush().Name.find("fh_")==0?1.0:1.5) && F.buildingReach(site)==2,"map size "+h.UID);
                }
                c.ok(F.openPanel(),"open");
                local a=F.Window, model=a.Model;
                c.ok(model.page=="news" && model.guide && F.milPage().Help,"first open starts the tour");
                c.ok(!F.openPanel() && !S.canOpenManualEvent(),"one window");
                c.ok(model.rows.len()>0 && st.isPaused() && st.isInputLocked(),"blocks map");
                model=F.uiDispatch([a.Token,a.Version,"refresh",""]);
                c.ok(!model.guide,"tour once");
                model=F.uiDispatch([a.Token,a.Version,"help",""]);
                c.ok(model.page=="help" && model.rows.len()>=5,"help");
                foreach (row in model.rows) if (row.id=="guide")
                {
                    local cmd=row.cmds[0];
                    model=F.uiDispatch([a.Token,a.Version,"act",cmd.id,row.id,cmd.epoch,cmd.rate]);
                    break;
                }
                c.ok(model.page=="news" && model.guide && model.level==0,"tour again");
                model=F.uiDispatch([a.Token,a.Version,"help",""]);
                model=F.uiDispatch([a.Token,a.Version,"back",""]);
                c.ok(model.page=="news" && !model.guide,"back");
                foreach (page in ["sites","units","jobs","local","allies"])
                {
                    model=F.uiDispatch([a.Token,a.Version,"tab",page]);
                    c.eq(model.page,page,"tab "+page);
                    c.ok(model.rows.len()>0 || model.empty!="" && "blank" in model && model.blank.page in F.WindowBuilders,"empty notice");
                }
                // The to-do button lists only what is urgent, soonest first. Old reports stay behind their filter.
                F.report("warning",h,s,F.D.Day+3);
                F.D.MissionLog.push({Day=1,Message="旧战报"});
                model=F.uiDispatch([a.Token,a.Version,"todo",""]);
                c.ok(model.page=="news" && model.todo>0 && model.filter==F.NewsGroups.todo && model.order==2,"to-do filter");
                c.eq(model.rows.filter(@(_,r) r.group==F.NewsGroups.todo).len(),model.todo,"to-do rows");
                c.ok(model.later==F.NewsGroups.old && model.rows.top().group==F.NewsGroups.old,"old reports");
                // A page opened from a tab keeps that tab lit.
                F.uiDispatch([a.Token,a.Version,"tab","sites"]);
                F.windowPage("facilities","设施",h.UID);
                c.eq(F.displayWindow().tab,"sites","lit tab");
                // Esc closes a top-level tab and leaves a child page one step at a time.
                model=F.uiDispatch([a.Token,a.Version,"tab","sites"]);
                c.eq(model.level,0,"tabs leave no steps");
                F.windowPage("facilities","设施",h.UID);
                c.eq(F.displayWindow().level,1,"child step");
                c.eq(F.uiDispatch([a.Token,a.Version,"back",""]).page,"sites","child back");
                c.ok(F.windowPage("facilities","设施",h.UID),"child");
                local f=F.displayWindow();
                local demo=F.uiLine(f,"subject","同一座城"), calls=0, price=w.getMoney();
                F.uiButton(demo,"测试支付",function(){++calls;w.addMoney(-1);return true;},"one","",h);
                local cmd=demo.cmds[0], act=[a.Token,a.Version,"act",cmd.id,demo.id,cmd.epoch,cmd.rate];
                local yes=clone act;yes[2]="yes";
                c.ok(F.uiDispatch(yes)==null && calls==0,"no bypass");
                c.ok(F.uiDispatch(act).ask!=null && calls==0,"confirmation");
                c.ok(F.uiDispatch([a.Token,a.Version,"back",""]).ask==null && calls==0,"cancel");
                F.uiDispatch(act);
                ++h.Epoch;
                F.uiDispatch(yes);
                c.ok(calls==0 && a.Model.status.find("易主")!=null,"epoch");
                --h.Epoch;
                demo=F.uiLine(a.Model,"subject2","新报价");
                F.uiButton(demo,"测试支付",function(){++calls;w.addMoney(-1);return true;},"one","",h);
                cmd=demo.cmds[0];act=[a.Token,a.Version,"act",cmd.id,demo.id,cmd.epoch,cmd.rate];
                yes=clone act;yes[2]="yes";
                F.uiDispatch(act);F.uiDispatch(yes);F.uiDispatch(yes);
                c.eq(calls,1,"one shot");
                c.eq(w.getMoney(),price-1,"one coin");
                F.uiDispatch([a.Token,a.Version,"close",""]);
                c.ok(F.Window==null && st.m.IsGamePaused==flag && st.isInputLocked()==locked && ::World.getSpeedMult()==speed,"unlock");
                c.ok(F.openPanel(),"reopen");
                c.ok(F.Window.Model.page=="news" && !F.Window.Model.guide,"no repeated tour");
                c.ok(F.uiDispatch(yes)==null && calls==1,"late response");
                F.uiFinish();
                local hidden=F.Enabled;
                F.Enabled=false;c.ok(!F.openPanel(),"disabled");
                F.Enabled=hidden;
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
