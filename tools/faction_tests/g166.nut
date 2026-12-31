local mod = ::Hooks.register("z_tmp_cavalry_test_g166", "1.0.0", "Faction combat 87");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    // Keep the test-only camera clear of the external update banner.
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g166",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_166",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local vis=M.Visuals;
                local c=T.newChecker(), units=[], cam=::Tactical.getCamera();
                local center=::Tactical.getTileSquare(x+5,y+2);
                local rows=[
                    "noble_pegasus_scout","noble_pegasus_knight","noble_gryphon_knight","goblin_bat_rider","goblin_sky_hunter",
                    "orc_sky_raider","orc_wyvern_rider",["Conscript","southern_eagle_archer","desert_eagle"],
                    ["Conscript","southern_eagle_archer","golden_eagle"],["PaleCrusaderPaladin","pale_crusader_paladin","sanctum_pegasus"],
                    ["Knight","knight","knight_warhorse"],["OrcWarrior","orc_warrior","war_boar"],"orc_shaman","goblin_infantry_sapper","noble_pegasus_knight"
                ];
                local leaders=["noble_citadel_marshal_boss","noble_aerie_commander_boss","southern_vizier_general_boss",
                    "southern_golden_eagle_captain_boss","southern_eagle_archer","goblin_king_boss","goblin_arch_shaman_boss","goblin_marshal_boss","goblin_infantry_sapper","orc_shaman"];
                local command=[];
                foreach(kind in ["north","south","court","holy"])
                {
                    local h=F.hubs(kind)[0];
                    foreach(i,role in F.Defense[kind])
                    {
                        if(i>=(kind=="north" || kind=="south"?2:3)) break;
                        command.push(F.troop(h,h.Roster[i],enemy));
                    }
                }
                local pages=["enemy","friend","hurt","lords","command","allied","hands","crown"],render=null;
                local kits=[
                    ["arming_sword","kite_shield"],["fighting_spear","heater_shield"],["billhook",null],
                    ["light_crossbow",null],null,null,null,
                    ["hunting_bow",null],["longaxe",null],["arming_sword","kite_shield"]
                ];
                local function checkVisor(a,tag)
                {
                    foreach (lid in ["helmet","armor"])
                        c.ok(a.getSprite(lid).HasBrush && a.getSprite(lid).Visible,tag+" "+lid);
                    foreach (lid in ["head","body","hair","beard","beard_top","injury","injury_body"])
                        if (a.hasSprite(lid)) c.ok(!a.getSprite(lid).Visible,tag+" covered "+lid);
                }
                local function cycleVisor(a)
                {
                    local inv=a.getItems(), helm=inv.getItemAtSlot(::Const.ItemSlot.Head);
                    local hp=a.getHitpoints(), face=a.getSprite("head").getBrush().Name;
                    for (local v=1;v<=4;++v)
                    {
                        helm.setVariant(v);
                        helm.setCondition(helm.getConditionMax());
                        c.eq(a.getSprite("helmet").getBrush().Name,helm.m.Sprite,"royal variant");
                        checkVisor(a,helm.m.Sprite);
                        helm.setCondition(helm.getConditionMax()*0.2);
                        a.setHitpoints(a.getHitpointsMax()/4);
                        a.onUpdateInjuryLayer();
                        checkVisor(a,helm.m.SpriteDamaged);
                    }
                    a.m.IsHidingHelmet=true;
                    inv.updateAppearance();
                    c.ok(a.getSprite("head").Visible && !a.getSprite("helmet").Visible,"hidden helmet restores face");
                    a.m.IsHidingHelmet=false;
                    inv.updateAppearance();
                    checkVisor(a,"show again");
                    helm.setCondition(0);
                    c.ok(a.getSprite("head").Visible && !a.getSprite("helmet").Visible,"broken helmet restores face");
                    c.ok(a.getSprite("injury").Visible,"injured face restored");
                    c.eq(a.getSprite("head").getBrush().Name,face,"same face");
                    helm.setCondition(helm.getConditionMax());
                    checkVisor(a,"repaired");
                    a.setHitpoints(hp);
                }
                local function crownRow()
                {
                    // Use engine-scaled layers and the same socket line for all five controls.
                    for (local i=0;i<5;++i)
                    {
                        local script="scripts/entity/tactical/enemies/"+(i==0?"goblin_fighter":"goblin_king_boss");
                        local t=clone ::Const.World.Spawn.Troops.BanditThug;
                        t.Script <- script; t.Faction <- enemy; t.Variant <- 0;
                        local a=T.spawnUnit(script,enemy,x+1+i*2,y,false);
                        units.push(a);
                        ::Tactical.Entities.setupEntity(a,t);
                        local bag=a.getItems(), helmet=bag.getItemAtSlot(::Const.ItemSlot.Head);
                        if (i<2 && helmet!=null) bag.unequip(helmet);
                        if (i==0) a.getSprite("head").setBrush("bust_goblin_01_head_01");
                        if (i==3)
                        {
                            helmet.setCondition(helmet.getConditionMax()/4);
                            local coat=bag.getItemAtSlot(::Const.ItemSlot.Body);
                            coat.setCondition(coat.getConditionMax()/4);
                            a.setHitpoints(a.getHitpointsMax()/4);
                        }
                        if (i==4) a.setFaction(pets);
                        T.ensureVisible(a,a.getTile());
                        foreach (lid in ["arms_icon","shield_icon","miniboss"])
                            if (a.hasSprite(lid)) a.getSprite(lid).Visible=false;
                        local head=a.getSprite("head"), crown=a.getSprite("helmet");
                        c.ok(head.Visible && head.HasBrush,"face visible "+i);
                        if (i>0)
                        {
                            c.eq(head.getBrush().Name,"bust_fh_face_0","king head");
                            c.eq(crown.Visible,i>1,"open crown");
                            foreach (lid in ["head","helmet","helmet_damage","injury","armor"])
                                if (a.hasSprite(lid) && a.getSprite(lid).Visible && a.getSprite(lid).HasBrush)
                                    c.eq(a.getSprite(lid).isFlippedHorizontally(),i==4,"crown facing "+i+" "+lid);
                        }
                        local dx=center.Pos.X-a.getTile().Pos.X+(i-2)*320;
                        // Leave status bars and the mouse cursor below the collar and hem.
                        local dy=center.Pos.Y-a.getTile().Pos.Y+110;
                        foreach (layers in [vis.RiderBodyLayers,vis.SocketLayers]) foreach (lid in layers)
                        {
                            if (!a.hasSprite(lid)) continue;
                            local sp=a.getSprite(lid);
                            if (!sp.HasBrush || !sp.Visible) continue;
                            local d=a.getSpriteOffset(lid);
                            sp.Scale*=2.0;
                            a.setSpriteOffset(lid,d==null?::createVec(dx,dy): ::createVec(dx+2*d.X,dy+2*d.Y));
                        }
                        a.setDirty(true);
                    }
                }
                render=function(idx)
                {
                    try
                    {
                        if (idx==0 || idx==3 || idx==4 || idx==7 || idx==pages.len())
                        {
                            foreach (a in units) { if (M.isMounted(a)) M.detach(a);T.despawnUnit(a); }
                            units.clear();
                        }
                        if (idx>=pages.len())
                        {
                            T.finishCase(1660,"test_1660_rider_gallery",c);
                            render=null;
                            T.CombatLockEnd=false;
                            done(ts);
                            return;
                        }
                        if (idx==7) crownRow();
                        else foreach (i,row in (idx>=4?command:idx==3?leaders:rows))
                        {
                            local px=x+1+2*(i%5),py=y+4-2*(i/5);
                            local tile=::Tactical.getTileSquare(px,py);
                            local generic=typeof row=="array", id=idx>=4?row.Script:generic?row[1]:row, a=null;
                            if (idx==0 || idx==3 || idx==4)
                            {
                                local t=clone ::Const.World.Spawn.Troops[generic?row[0]:"BanditThug"];
                                t.Script <- generic?M.Enemies.mountedScriptOf(id,row[2]):"scripts/entity/tactical/enemies/"+id;
                                t.Variant <- i==14?1:0; t.Faction <- enemy;
                                if (idx==4) t=row;
                                a=T.spawnUnit(t.Script,enemy,px,py,false);
                                if (idx==0 && (i<7 || i==14)) a.attachFlightMountIfNeeded();
                                ::Tactical.Entities.setupEntity(a,t);
                                if (i==14 && idx==0)
                                {
                                    local bag=a.getItems();
                                    foreach(slot in [::Const.ItemSlot.Mainhand,::Const.ItemSlot.Offhand])
                                    {
                                        local it=bag.getItemAtSlot(slot);
                                        if(it!=null) bag.unequip(it);
                                    }
                                    F.give(a,"weapons/arming_sword",false,false);
                                    F.give(a,"shields/kite_shield",false,false);
                                }
                                a.getSkills().onCombatStarted();
                                units.push(a);
                            }
                            else
                            {
                                a=units[i];
                                a.setFaction(idx==1 || idx>=5?pets:enemy);
                                if (idx==6 && (i<4 || i>=7))
                                {
                                    if (i<2) cycleVisor(a);
                                    local kit=kits[i];
                                    T.equipLoadout(a,"scripts/items/weapons/"+kit[0],kit[1]==null?null:"scripts/items/shields/"+kit[1],
                                        "scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
                                }
                                if (idx==2)
                                {
                                    local state=M.getState(a);
                                    if (state!=null && state.Riding)
                                    {
                                        if (S.Flight.isAirborne(a)) S.Flight.landActor(a,"active",null,0);
                                        state.Record.Dur=state.Record.DurMax/3;
                                        state.Record.ArmorVal=state.Record.ArmorVal/4;
                                    }
                                    local helm=a.getItems().getItemAtSlot(::Const.ItemSlot.Head);
                                    if (helm!=null) helm.setCondition(helm.getConditionMax()*0.25);
                                    a.setHitpoints(a.getHitpointsMax()/3);
                                    if ("setAppearance" in a) a.setAppearance();
                                }
                            }
                            if (M.isMounted(a))
                            {
                                if (S.Flight.Visuals.isFlyingMountState(a,M.getState(a))) S.Flight.Visuals.refreshActor(a);
                                else vis.refreshActor(a);
                            }
                            if (idx>=3 && idx<=5 && i<2) checkVisor(a,pages[idx]+" "+id);
                            if (idx==6 && i<2)
                                c.ok(a.getSprite("head").Visible && a.getSprite("body").Visible,"open gear restores base layers");
                            T.ensureVisible(a,tile);
                            local fields="";
                            foreach(lid in ["body","head","helmet","armor","surcoat","rf_surcoat_adornment","head_detail","arms_icon","shield_icon"])
                            {
                                if (!a.hasSprite(lid)) continue;
                                local sp=a.getSprite(lid);
                                if (!sp.HasBrush || !sp.Visible) continue;
                                if (lid=="arms_icon" || lid=="shield_icon")
                                    c.eq(sp.isFlippedHorizontally(),!a.isAlliedWithPlayer(),id+" native "+lid);
                                if (sp.getBrush().Name.find("pale_rider_")==0)
                                    c.eq(sp.isFlippedHorizontally(),lid=="rf_surcoat_adornment"?!a.isAlliedWithPlayer():a.isAlliedWithPlayer(),id+" "+lid);
                                fields+=lid+"="+sp.getBrush().Name+(sp.isFlippedHorizontally()?"-":"+")+",";
                            }
                            local st=M.getState(a);
                            local mount=st!=null && st.Riding?st.Record.Mount:"none";
                            if (idx==4 && row.FH_Profile.Mount!="") c.eq(mount,row.FH_Profile.Mount,"actual mount "+id);
                            if (mount!="none")
                            {
                                local look=vis.computeLayout(a,st.Family.ID,!a.isAlliedWithPlayer(),mount);
                                local lift=a.getSpriteOffset("pale_mount_back").Y-look.Mount.Y;
                                c.ok(::Math.abs(a.getSpriteOffset("body").Y-look.Rider.Y-lift)<1.0,"seat coupling "+id);
                                if(S.Flight.isAirborne(a)) c.ok(lift>=13 && lift<=30,"hover "+id);
                            }
                            T.logPair("pose",{page=pages[idx],id=id,mount=mount,parts=fields});
                            c.ok(a.hasSprite("head") && a.getSprite("head").HasBrush,id+" head");
                        }
                        T.lightArena();
                        cam.zoomTo(1.03,2.0);
                        cam.setPos(center.Pos);
                        ::Time.scheduleEvent(::TimeUnit.Real,1300,function(_)
                        {
                            cam.setPos(center.Pos);
                            T.logPair("screen_capture",{page=pages[idx]});
                            ::Time.scheduleEvent(::TimeUnit.Real,2300,render,idx+1);
                        },null);
                    }
                    catch(e)
                    {
                        c.ok(false,"inspect sprites "+e);
                        T.finishCase(1660,"test_1660_rider_gallery",c);
                        T.CombatLockEnd=false;
                        done(ts);
                    }
                };
                ::Time.scheduleEvent(::TimeUnit.Real,1200,render,0);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
