// Observe the real intelligence page builders and Chromium metrics without submitting actions.
local mod=::Hooks.register("z_tmp_cavalry_test_g180","1.0.0","Faction text and navigation");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T=::CavTest,S=::PaleSovereign,F=S.FH;
    T.registerGroup(mod,"g180",{
        Title="Faction viewports",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=true,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), screen=world.getEventScreen(), user=world.getPlayer(), player=::World.Assets;
            local baseCamp=F.site(F.getHub("barbarian")), id=baseCamp.getID().tostring(), chief=F.hubs("north")[0];
            local tribe=F.getHub("orc_mirefang"), z=F.frontierState(), seen=0, index=0, show=null;
            local pages=[
                ["front","北境与冥界","","winter.relation"],["news","当前威胁","",""],["sites","据点与设施","",""],
                ["facilities","附属设施",chief.UID,""],["units","运输与军队","",""],["jobs","合同与求援","",""],
                ["local","附近行动","",""],["northCamp","营地服务",id,"relation"],
                ["northCaptives","交还俘虏",id,""],["northReturnPrompt","交还俘虏",id,""],["northTrade","北地换物场",id,""],
                ["northHire","部众火塘",id,""],["northJobs","部落委托",id,""],["northCraft","北地剥制师",id,""],
                ["northBarber","战纹理发师",id,""],["tribal","部落往来",tribe.UID,""],["allies","占领与随军","",""],
                ["order","王庭议事厅","court",""],["games","比武与御苑","",""],["history","战报与回执","",""],
                ["help","操作帮助","",""],["prompt","确认","",""],
                ["scoutGuide","侦察与暗算","","scout","scheme"],["remoteGuide","北境与冥界","","","front"],
                ["purgeOrder","王庭议事厅","court","","order"],["signetTarget","合同与求援","","","jobs"],
                ["audience","王庭议事厅","court","audience","order"]
            ];
            local function finish()
            {
                F.uiFinish();
                c.eq(seen,pages.len(),"page count");
                c.ok(!world.isInputLocked(),"world unlock");
                T.finishCase(1800,"test_180_text_and_controls",c);
                done();
            }
            F.D.Day=126;
            world.setPause(true);
            S.set("IntroPending",0);
            player.addMoney(19000);player.addBusinessReputation(2000);
            F.D.Court.Proof="头目";F.D.Court.Invited=true;
            F.signPact();F.opinion("layout","trust",[50,10]);
            z.NorthRelation=86;F.syncNorth();
            local prisoner=::new("scripts/items/misc/hsc_captive_item");
            prisoner.HSC_setup("militia_background","寒岭鹰骑手",11,1,true,
                {__origin_uid="test.180",__origin_script="barbarian_frost_eagle_rider",__origin_faction="barbarian"},700);
            player.getStash().add(prisoner);
            z.Intimidation[tribe.Kind]=100;
            local rec=F.tribeLedger(tribe.Kind);
            rec.Last=126;rec.Choice="pending";rec.LastChange="摧毁附属设施 +8（第 126 天）";
            foreach (h in F.hubs())
            {
                local s=F.site(h);
                if (s!=null) s.setDiscovered(true);
                foreach (child in h.Children)
                {
                    local site=F.entity(child.ID);
                    if (site!=null) site.setDiscovered(true);
                }
            }
            F.report("warning",chief,F.site(F.getHub("orc_skullsplitter")),129);
            F.report("warning",chief,F.site(tribe),133);
            F.WindowFeed.clear();
            F.D.MissionLog.push({Day=125,Message="腐鳞毒沼氏族援军已抵达赤疤颅骨营，双足飞龙峭壁巢将在第 132 天恢复运作。"});
            local function approach(s)
            {
                local t=F.departure(s);
                user.setPos(t==null?s.getPos():t.Pos);
            }
            local scoutHome=null, scoutGoal=null;
            approach(baseCamp);
            screen.fhLayoutReport <- function(data)
            {
                if (index>=pages.len()) return;
                local page=pages[index][0];
                c.eq(data.page,page,"capture order");
                c.ok(data.nodes>0 && data.error=="","layout "+page+" "+data.error);
                T.logPair("fh_metrics",{view=page,rows=data.rows,nodes=data.nodes,clip=data.clip,short=data.short,missing=data.missing,types=data.types});
                if (data.sample!="") ::logInfo("[FH_BOUNDS] "+page+" "+data.sample);
                c.eq(data.short,0,"truncated labels "+page+" "+data.types);
                c.eq(data.missing,0,"unavailable artwork "+page);
                c.eq(data.clip,0,"clipped controls "+page+" "+data.types);
                ++seen; ++index;
                T.logPair("screen_capture",{page=page,stableMs="stableMs" in data?data.stableMs:0});
                // The client acknowledges each completed screenshot before advancing.
                if ("captured" in data && !data.captured) {finish();return;}
                ::Time.scheduleEvent(::TimeUnit.Real,"captured" in data?35:2250,show,null);
            };
            show=function(_)
            {
                try
                {
                    if (index>=pages.len()) {finish();return;}
                    local row=pages[index], key=row[0];
                    if (key=="tribal") approach(F.site(tribe));
                    if (key=="units")
                    {
                        local tile=baseCamp.getTile().SquareCoords;
                        F.milPage().Reports.layout <- {Name="北方贵族远征军",Side="北方诸侯",X=tile.X,Y=tile.Y,Time=F.D.Day*24,
                            State="outbound",Kind="expedition",Source=chief.Name,Target=tribe.Name,Lost=false,Hint=24,ETA=4,Cargo=true};
                    }
                    if (key=="jobs")
                    {
                        local spec=F.FrontSpecs.n8;
                        z.Job <- "layout";
                        z.Contracts.layout <- {State="active",Key="n8",UID="layout",Title=spec.Name,Goal=spec.Goal,
                            Target=baseCamp.getID(),End=148,Pay=spec.Pay,Bonus="护送完成后获得额外的北地关系。",North=true,Advance=400};
                    }
                    if (key=="local" && "layout" in z.Contracts) {delete z.Contracts.layout;delete z.Job;}
                    if (key=="scoutGuide")
                    {
                        scoutHome=F.getHub("orc_bloodfang");scoutGoal=F.neighborTribe(scoutHome);
                        if (scoutGoal==null) throw "no reachable tribe";
                        approach(baseCamp);
                        row[2]=F.site(scoutHome).getID().tostring();
                    }
                    if (key=="remoteGuide")
                    {
                        local start=F.site(scoutHome), dest=F.site(scoutGoal);
                        local patrol=F.newParty(scoutHome,start,dest,"patrol","部落巡军",F.makeFoot(scoutHome,4));
                        if (patrol==null) throw "no guide patrol";
                        patrol.Mission="patrol";
                        if (!F.payTrick(start,"scout")) throw "no scout";
                        c.ok(F.travelDist(start)>1 && F.guideIntel(scoutHome,patrol) && F.guideBlock(scoutHome,patrol,scoutGoal)=="","remote intel");
                        row[3]="guide."+patrol.UID+"."+scoutGoal.UID;
                    }
                    if (key=="purgeOrder")
                    {
                        S.set("CrusaderStage",1);
                        local h=F.getHub("holy"), court=F.getHub("court"), a=court.Children[1];
                        F.D.Court.Exposed=true;
                        local g=F.newParty(h,F.site(h),F.entity(a.ID),"purge","圣廷焚巢队",F.makeFoot(h,4));
                        if (g==null) throw "no expedition";
                        g.Mission="purge";g.Facility=a.UID;
                        F.requestRelief(court,a,g);
                        row[3]="purge."+g.UID;
                    }
                    if (key=="signetTarget")
                    {
                        F.D.Crises.Live <- "noble";F.D.Crises.Epoch <- 915;
                        chief.Children[0].Active=false;
                        foreach (k,v in chief.Cap) F.credit(chief,k,v,"Delivered",false);
                        if (F.sendCargo(chief,F.hubs("north")[1],{Manpower=12},"贵族补给车队")==null) throw "no caravan";
                        local v=F.beginStory("E6");
                        if (v==null) throw "no signet";
                        F.storyChoice(v,0);
                        row[3]="signet."+v.UID;
                    }
                    if (key=="audience")
                    {
                        F.breakPact(false);F.D.Court.RefuseUntil=0;
                        approach(F.site(F.getHub("court")));
                        c.ok(F.canRequestAudience(),"active request at court");
                    }
                    if (F.Window==null && !F.openPanel(null,"front")) throw "open intelligence";
                    local view=row.len()>4?row[4]:key=="prompt"?"news":key=="northReturnPrompt"?"northCaptives":key;
                    if (!F.windowPage(view,row[1],row[2],row[3],false)) throw "no builder "+key;
                    local m=F.displayWindow();
                    if (row.len()>4)
                    {
                        local hit=false;
                        foreach (line in m.rows) if (line.id==row[3]) hit=true;
                        c.ok(hit,"current target "+key);
                    }
                    if (view=="northCaptives")
                    {
                        c.eq(m.rows.len(),1,"camp exchange candidate");
                        local item=m.rows[0], cmd=item.cmds[0];
                        c.ok(cmd.disabled=="" && cmd.ask && cmd.label=="交还","camp exchange confirmation");
                        if (key=="northReturnPrompt")
                        {
                            m=F.windowInput([m.token,m.version,"act",cmd.id,item.id,cmd.epoch,cmd.rate]);
                            c.ok(m.ask!=null && !prisoner.m.HSC_Used,"preview only");
                        }
                    }
                    if (key=="northTrade" || key=="northHire")
                    {
                        local expected=key=="northTrade"?F.NorthGoods.len()+((F.on("OrcHub") || S.countItems("misc.orc_black_iron_ingot")>0)?1:0):F.NorthHearth.len();
                        c.eq(m.rows.len(),expected,"all offers");
                        foreach (r in m.rows) c.eq(r.cmds.len(),1,"offer button "+r.id);
                    }
                    if (key=="prompt") m.ask={action="确认进入部落交涉",name="腐鳞毒沼氏族 · 双足飞龙峭壁巢",
                        text="交出一件重铸武器，换取飞龙毒腺，偶尔可得飞龙蛋。蛋只能作为材料。\n战团克朗　195000 → 192000\n附近敌军仍会攻击。"};
                    if (key=="news" || key=="northHire" || key=="northTrade" || key=="northCamp" || key=="front" || key=="tribal")
                        c.ok(m.rows.len()>0,"populated "+key);
                    c.ok(F.uiPush("openFactionMap",m),"open "+key);
                    c.ok(F.uiPush("fhCheckLayout",key),"inspect "+key);
                }
                catch (e) {c.ok(false,"layout "+index+" "+e);finish();}
            };
            ::Time.scheduleEvent(::TimeUnit.Real,1900,show,null);
        }
    });
},::Hooks.QueueBucket.VeryLate);
