local mod = ::Hooks.register("z_tmp_cavalry_test_g99", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g99",{
        Title="Faction world 99", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local hc=::HumanSlaveCapture, cap=S.CaptureCamp, stash=::World.Assets.getStash(), roster=::World.getPlayerRoster();
            local ww=::World.Assets, count=roster.getSize(), items=[];
            local c=T.newChecker();
            local function add(name,champ,holy)
            {
                local it=::new("scripts/items/misc/hsc_captive_item");
                local b={};
                if (holy) b["_pale_crusader"] <- "1";
                b["_net"] <- "1";
                it.HSC_setup("militia_background",name,7,1,champ,b,413);
                stash.add(it);
                items.push(it);
                return it;
            }
            local function finish(msg)
            {
                if(msg!="") c.ok(false,msg);
                if(S.inLedger()) S.closeLedger();
                T.finishCase(990,"test_990_intake_desk",c);
                ::Time.scheduleEvent(::TimeUnit.Real,600,function(_){done();},null);
            }
            S.set("IntroPending",0);
            world.setPause(true);
            local live=add("民兵",false,false), dead=add("蛮王",true,false), zeal=add("圣廷猎巫人",false,true);
            local pile=::new("scripts/items/accessory/wardog_item");
            pile.setType(::Const.Companions.TypeList.Direwolf);
            stash.add(pile);
            local before=hc.countCaptives(), nn=S.undead().len();
            local function place(_)
            {
                try
                {
                    local screen=world.getEventScreen(), first=live.getInstanceID(), second=dead.getInstanceID(), third=zeal.getInstanceID();
                    local z=screen.onPaleAcquisition([third,"recruit"]);
                    c.ok(!z.ok && !zeal.m.HSC_Used && hc.countCaptives()==before,"no living crusader");
                    c.ok(!screen.onPaleAcquisition([first,"bad"]).ok,"reject invalid");
                    local r=screen.onPaleAcquisition([first,"recruit"]);
                    c.ok(r.ok && roster.getSize()==count+1 && live.m.HSC_Used,"living recruit once "+r.msg);
                    c.ok(!screen.onPaleAcquisition([first,"convert"]).ok && roster.getSize()==count+1,"stale id rejected");
                    local u=screen.onPaleAcquisition([second,"convert"]);
                    c.ok(u.ok && S.undead().len()==nn+1 && dead.m.HSC_Used,"convert once "+u.msg);
                    c.ok(!screen.onPaleAcquisition([second,"recruit"]).ok && roster.getSize()==count+2,"cannot recruit twice");
                    c.eq(hc.countCaptives(),before-2,"inventory reconciled");
                    local champions=0;
                    foreach (a in S.undead()) if (a.getFlags().has("PaleCaptiveChampion"))
                    {
                        c.ok(a.getLevel()<=5 && a.getLevel()>1,"capped conversion");
                        ++champions;
                    }
                    c.eq(champions,1,"one tarnished champion");
                    c.ok(zeal.getTooltip().len()>2 && pile.getTooltip().len()>2,"tips with affixes");
                    T.logPair("intake_result",{count=hc.countCaptives(),champions=champions,roster=roster.getSize()});
                    finish("");
                }
                catch(e) { finish("action: "+e); }
            }
            local function page(_)
            {
                try
                {
                    c.ok(S.ledgerGo("x_acquisition",0,""),"enter roster");
                    local data=S.buildLedgerData().board;
                    local h=0,co=0,b=0;
                    foreach (row in data.rows)
                    {
                        if (row.kind=="human") ++h;
                        if (row.kind=="bound") ++co;
                        if (row.kind=="beast") ++b;
                    }
                    c.ok(h==before && co>0 && b>0,"separate inventories "+h+"/"+co+"/"+b);
                    c.ok(data.net>=data.regular && data.max==12,"live settings");
                    ::Time.scheduleEvent(::TimeUnit.Real,900,function(_){
                        T.logPair("screen_capture",{page="intake"});
                        ::Time.scheduleEvent(::TimeUnit.Real,2150,place,null);
                    },null);
                }
                catch(e){ finish("panel: "+e); }
            }
            ::Time.scheduleEvent(::TimeUnit.Real,1600,function(_)
            {
                try
                {
                    c.ok(S.openEvent("camp",true),"open camp");
                    ::Time.scheduleEvent(::TimeUnit.Real,850,function(_){
                        T.logPair("screen_capture",{page="home"});
                        ::Time.scheduleEvent(::TimeUnit.Real,2000,page,null);
                    },null);
                }
                catch(e){ finish("camp: "+e); }
            },null);

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
