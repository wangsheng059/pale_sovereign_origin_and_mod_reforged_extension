local mod = ::Hooks.register("z_tmp_cavalry_test_g167", "1.0.0", "Pale camp page tour");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, H = ::Stronghold;
    T.registerGroup(mod,"g167",{
        Title="Faction world 167", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts, MC=M.Content, w=::World.Assets, c=T.newChecker();
            S.set("IntroPending",0);
            world.setPause(true);
            w.addMoney(30000);
            S.set("Oath",S.Oath.Champion);

            local player=world.getPlayer(), fm=::World.FactionManager;
            local castleTile=F.findPlot(F.site(F.hubs("north")[0]),{Terrain=["Plains"]});
            local house=H.getPlayerFaction();
            if (house==null)
            {
                house=::new("scripts/factions/stronghold_player_faction");
                house.setID(fm.m.Factions.len());
                house.setName("古堡");
                house.m.Banner=w.getBannerID();
                house.setDiscovered(true);
                house.m.PlayerRelation=100;
                house.updatePlayerRelation();
                fm.m.Factions.push(house);
                house.onUpdateRoster();
                local foes=::new("scripts/factions/stronghold_enemy_faction");
                foes.setID(fm.m.Factions.len());
                fm.m.Factions.push(foes);
            }
            local castle=::World.spawnLocation("scripts/entity/world/settlements/stronghold_player_base",castleTile.Coords);
            house.addSettlement(castle);
            castle.startUpgrading();
            castle.onBuild();
            castle.finishUpgrading(true);
            castle.m.Size=4;
            foreach (key in ["pale_soul_furnace","pale_salt_cellar","pale_soul_anvil","pale_mausoleum","pale_dead_barracks","pale_sacrifice_pit"])
                castle.addBuilding(::new("scripts/entity/world/settlements/buildings/"+key+"_building"));
            if (!S.castleHas(castle,"pale_sacrifice_pit"))
            {
                local pit=::new("scripts/entity/world/settlements/buildings/pale_sacrifice_pit_building");
                pit.setSettlement(castle);
                castle.m.Buildings.push(pit);
            }
            player.setPos(castle.getPos());
            S.changeReserve(60);
            local stash=w.getStash(), pet=S.mainPet();
            foreach (id in ["bone_nag","nether_bone_wyvern","warhorse","undead_direwolf"])
                stash.add(M.makeMountItem(M.newRecord(id)));
            for (local i=0;i<6;++i) stash.add(::new("scripts/items/misc/pale_jade_item"));
            for (local i=0;i<4;++i) stash.add(::new("scripts/items/misc/pale_chain_item"));
            for (local i=0;i<2;++i) stash.add(::new("scripts/items/misc/hsc_captive_item"));
            foreach (id in ["trade/salt_item","trade/salt_item","loot/gemstones_item"]) stash.add(::new("scripts/items/"+id));
            foreach (i,kind in ["skeleton","archer","zombie"])
            {
                local bro=S.createUndead(kind);
                S.castleTrain(bro,8-i*3);
                if (i==0) bro.setHitpoints(bro.getHitpointsMax()/2);
            }
            c.ok(pet!=null,"starter coffin");
            S.petSet(pet,"Species.2",1);
            S.petSet(pet,"Devours",1);
            pet.m.Wounds=40;
            S.saveSoulboundPending([{ Class="legion", Name="锁魂老兵", Stats=[70,62,18,8,95,105,35,48], Legacy="", LegacyName="盾牌专精", Items=[] }]);
            S.savePendingList("Recall",[S.snapshotBro(S.undead()[0])]);
            S.savePendingList("Convert",[S.snapshotBro(S.undead()[1])]);

            local function finish(msg)
            {
                if (msg!="") c.ok(false,msg);
                if (S.inLedger()) S.closeLedger();
                T.finishCase(1671,"test_1671_page_tour",c);
                ::Time.scheduleEvent(::TimeUnit.Real,600,function(_){done();},null);
            }
            local function job(key) { foreach (i,r in S.CastleJobs) if (r.Key==key) return i; return 0; }
            // The craft list is caught twice: the page script then moves to the bone dragon on its own.
            local tour=[
                ["castle","castle",null], ["castle_forge","forge",null],
                ["x_forge_job","craft",@() S.ForgeJob=job("mount_craft")], ["","dragon",null],
                ["x_mount_workshop","workshop",null], ["x_reserve","reserve",null], ["x_jade_champion","jade",null],
                ["castle_salt","salt",null], ["castle_barracks","barracks",null], ["castle_tombs","tombs",null], ["x_recall","recall",null], ["soulbound","soulbound",null], ["x_roster","roster",null], ["","roster_2",null], ["","roster_3",null], ["tier_branch","branch",null],
                ["x_leader","leader",@() S.set("Oath",S.Oath.Scourge)], ["x_pale_hub","hub",null], ["x_mounts_prep","prep",null]
            ];
            local pages=["castle","castle_forge","castle_salt","castle_rite_0","castle_tombs","castle_barracks","castle_sacrifice","x_castle_sacrifice_pick","x_castle_tomb_recruits","x_reserve","x_mend","x_strip","x_strip_pick","x_slaughter","x_pet_cure",
                "x_strip_soul","x_twin","x_recall","x_convert","x_ritual","x_jade_champion","x_leader","x_leader_aura","x_limit","x_scourge_refine","limb_roster","limb_pick","graft_roster","x_graft","x_reserve_pick","shackle","refine","soulbound",
                "x_mount_workshop","x_mount_craft","x_mount_slaughter","x_mount_repair","x_mount_bind","x_mount_carrion","x_mount_teach"];
            local function open(id)
            {
                local ev=S.ledgerEvent();
                ev.setScreen(ev.getScreen(id));
                return ev;
            }
            // Every list page is drawn under both oaths, then the first free row is really pressed.
            local function sweep(press)
            {
                foreach (oath in [S.Oath.Champion,S.Oath.Scourge])
                {
                    S.set("Oath",oath);
                    S.EmbalmUnit=S.undead()[0].getID();
                    S.PickUnitID=S.EmbalmUnit;
                    S.PickValue="crown";
                    foreach (it in stash.getItems()) if (it!=null && it.getID()=="misc.hsc_captive") S.SacrificeItemID=it.getInstanceID();
                    local list=clone pages;
                    if (oath==S.Oath.Champion) list.remove(list.find("x_scourge_refine"));
                    foreach (i,r in S.CastleJobs) if (S.jobRouteOK(i)) list.push("job:"+i);
                    foreach (id in list)
                    {
                        local name=id;
                        try
                        {
                            local page=id;
                            if (id.find("job:")==0) { S.ForgeJob=id.slice(4).tointeger(); page="x_forge_job"; name=S.CastleJobs[S.ForgeJob].Key; }
                            if (press) { S.changeReserve(20); w.addMoney(9000); }
                            local ev=open(page), craft=S.CraftPage, opts=ev.m.ActiveScreen.Options;
                            c.ok(S.LastPageHint=="CRAFT",name+" uses the list view");
                            c.ok(craft.rows.len()>0 || craft.empty!="",name+" says why it is empty");
                            c.ok(opts.len()>craft.rows.len(),name+" keeps a way back");
                            foreach (row in craft.rows)
                                if (row.icon=="" || row.name=="" || row.kind=="" || row.state=="") { c.ok(false,name+" row "+row.name+" lacks a field"); break; }
                            T.logPair("page",{id=name,oath=oath,rows=craft.rows.len(),empty=craft.empty});
                            if (!press) continue;
                            foreach (row in craft.rows)
                                if (row.off=="")
                                {
                                    local got=opts[row.opt].getResult(ev);
                                    c.ok(got!=0,name+" action "+row.verb+" "+row.name);
                                    break;
                                }
                        }
                        catch (e) { c.ok(false,name+": "+e); }
                    }
                }
                S.set("Oath",S.Oath.Champion);
            }
            local step=null, at=0;
            step=function(_)
            {
                if (at>=tour.len()) { sweep(true); return finish(""); }
                local stop=tour[at++];
                try
                {
                    if (stop[2]!=null) stop[2]();
                    if (stop[0]!="")
                    {
                        local ev=S.ledgerEvent();
                        if (ev==null) return finish("closed before "+stop[1]);
                        if (stop[0]=="tier_branch") ev.m.TierUnit=S.undead()[0].getID();
                        ev.setScreen(ev.getScreen(stop[0]));
                        world.getEventScreen().show(ev);
                        foreach (o in ev.m.ActiveScreen.Options)
                            c.ok(typeof o.Text=="string" && o.Text.find("登阶")==null,stop[1]+" wording");
                    }
                }
                catch (e) { return finish(stop[1]+": "+e); }
                ::Time.scheduleEvent(::TimeUnit.Real,1300,function(_)
                {
                    T.logPair("screen_capture",{page=stop[1]});
                    ::Time.scheduleEvent(::TimeUnit.Real,2200,step,null);
                },null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real,1600,function(_)
            {
                try
                {
                    c.ok(S.castleHere()!=null,"castle here");
                    c.eq(MC.castleTierOf(castle),4,"tier 4");
                    c.ok(S.openEvent("camp",true),"open camp");
                    sweep(false);
                    ::Time.scheduleEvent(::TimeUnit.Real,900,step,null);
                }
                catch(e){ finish("camp: "+e); }
            },null);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
