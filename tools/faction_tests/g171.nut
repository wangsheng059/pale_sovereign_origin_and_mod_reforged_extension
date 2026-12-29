// Controlled 94% tactical gallery. All magnification is performed by the client.
local mod = ::Hooks.register("z_tmp_cavalry_test_g171", "1.0.0", "Layered field art");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    ::include("pale_sovereign/field_study_h");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts, F = S.Flight, H = S.FieldStudyH;
    T.registerGroup(mod,"g171",{
        Title = "Layered mounts and marshal", Kind = "world", Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local enemy = ::Const.Faction.Enemy, friendly = ::Const.Faction.PlayerAnimals;
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_171",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+7, y = ar.Y+4;
                local c = T.newChecker(), cam = ::Tactical.getCamera(), center = ::Tactical.getTileSquare(x+2,y-3);
                local ids = ["hedge_knight","knight","noble_pegasus_knight","noble_gryphon_knight",
                    "orc_wyvern_rider","goblin_bat_rider","wild_giant_spider","noble_citadel_marshal_boss"];
                local mounts = ["warhorse","knight_warhorse","royal_pegasus","royal_gryphon",
                    "wyvern_tamed","cave_bat","none","none"];
                local pages = ["normal","mirror","equip","double_01_02","double_03_04","double_05_06","double_07_08"];
                local actors = [], controls = {}, render = null;
                // No dynamic hover offsets in a fixed pose comparison.
                F.Visuals.isBobAllowed = function() { return false; };
                local function finish()
                {
                    T.finishCase(1710,"test_1710_layered_field_study",c);
                    render = null;
                    T.CombatLockEnd = false;
                    done(ts);
                }
                local function spawn(i, px, py)
                {
                    local kind = i==0 ? "HedgeKnight" : i==1 ? "Knight" : "BanditThug";
                    local t = clone ::Const.World.Spawn.Troops[kind];
                    t.Script <- i<2 ? M.Enemies.mountedScriptOf(ids[i],mounts[i]) : "scripts/entity/tactical/enemies/"+ids[i];
                    t.Faction <- enemy;
                    t.Variant <- 0;
                    local a = T.spawnUnit(t.Script,enemy,px,py,false);
                    if (i>=2 && i<=5) a.attachFlightMountIfNeeded();
                    if (i!=6)
                    {
                        ::Tactical.Entities.setupEntity(a,t);
                        a.getSkills().onCombatStarted();
                    }
                    return a;
                }
                local function equip(a,i)
                {
                    // Only replace the two hand slots, keeping the existing body and helmet.
                    local items = a.getItems();
                    foreach (slot in [::Const.ItemSlot.Mainhand,::Const.ItemSlot.Offhand])
                    {
                        local old = items.getItemAtSlot(slot);
                        if (old!=null && old!=-1) items.unequip(old);
                    }
                    local weapon = i<2 ? "hand_axe" : i<4 ? "arming_sword" : "hunting_bow";
                    items.equip(::new("scripts/items/weapons/"+weapon));
                    if (i<4) items.equip(::new("scripts/items/shields/heater_shield"));
                    a.getSkills().update();
                }
                local function inspect(a,i,page,zoom)
                {
                    local swap = page=="equip" && i<6, fields = "", count = 0, seen = {};
                    foreach (id in H.slots(i))
                    {
                        c.ok(!(id in seen),ids[i]+" duplicate slot "+id);
                        seen[id] <- true;
                        if (!c.ok(a.hasSprite(id),ids[i]+" missing slot "+id)) continue;
                        local spr = a.getSprite(id);
                        if (!c.ok(spr.Visible && spr.HasBrush,ids[i]+" hidden "+id)) continue;
                        local name = spr.getBrush().Name;
                        local hand = id=="arms_icon" || id=="shield_icon";
                        c.eq(name.find("h5_")==0,!(swap && hand),ids[i]+" brush "+id+" "+name);
                        if (hand) c.eq(spr.isFlippedHorizontally(),!a.isAlliedWithPlayer(),ids[i]+" direction "+id);
                        if (page=="normal") controls[i+"_"+id] <- {Scale=spr.Scale,Brush=name};
                        if (zoom==2.0)
                        {
                            local ref = controls[i+"_"+id];
                            c.eq(name,ref.Brush,ids[i]+" same artwork "+id);
                            c.approx(spr.Scale,2.0*ref.Scale,0.001,ids[i]+" native 2x scale "+id);
                        }
                        fields += id+"="+name+",";
                        ++count;
                    }
                    c.ok(count>=3,ids[i]+" separate visible layers");
                    foreach (id in ["arms_icon","shield_icon"])
                    {
                        local visible = a.hasSprite(id) && a.getSprite(id).HasBrush && a.getSprite(id).Visible;
                        c.eq(visible,id=="arms_icon"?i<6:i<4,ids[i]+" active "+id);
                    }
                    local baseSprite = a.getSprite("socket"), off = a.getSpriteOffset("socket");
                    local cx = zoom>1 ? (i%2==0?-325:325) : 0;
                    local cy = zoom>1 ? 208 : 0;
                    c.ok(baseSprite.HasBrush && baseSprite.Visible,ids[i]+" socket");
                    c.eq(baseSprite.getBrush().Name,"bust_base_"+H.SocketBrush[i],ids[i]+" base brush");
                    c.approx(baseSprite.Scale,H.SocketScale[i]*zoom,0.001,ids[i]+" base scale");
                    c.approx(off.X,cx,0.1,ids[i]+" base x");
                    c.approx(off.Y,cy+H.SocketY[i]*zoom,0.1,ids[i]+" base y");
                    if (i==7)
                    {
                        local emblem = a.getSprite("miniboss"), pos = a.getSpriteOffset("miniboss");
                        c.ok(emblem.Visible && emblem.HasBrush,"marshal emblem");
                        c.approx(emblem.Scale,baseSprite.Scale,0.001,"emblem scale");
                        c.approx(pos.X,off.X,0.1,"emblem x");
                        c.approx(pos.Y,off.Y,0.1,"emblem y");
                    }
                    T.logPair("field_art",{page=page,slot=i,id=ids[i],mount=mounts[i],layers=count,zoom=zoom,parts=fields,
                        socket=baseSprite.getBrush().Name,socketScale=baseSprite.Scale,socketX=off.X,socketY=off.Y});
                }
                render = function(p)
                {
                    try
                    {
                        if (p==pages.len()) { finish(); return; }
                        local page = pages[p];
                        local focus = p >= 3 ? ::Tactical.getTileSquare(x,y+3) : center;
                        local first = 0;
                        local zoom = 1.0;
                        local count = 8;
                        if (p >= 3)
                        {
                            first = 2 * (p - 3);
                            zoom = 2.0;
                            count = 2;
                            foreach (a in actors) { H.release(a); if (M.isMounted(a)) M.detach(a); T.despawnUnit(a); }
                            actors.clear();
                        }
                        for (local j=0; j<count; ++j)
                        {
                            local i=first+j;
                            if (p==0 || p>=3)
                            {
                                local px=x+(p>=3?2*j-1:3*(j%4)-3);
                                local py=y+(p>=3?0:-1-4*(j/4));
                                actors.push(spawn(i,px,py));
                            }
                            local a=actors[j];
                            H.release(a);
                            a.setFaction(p==1?enemy:friendly);
                            if (p==2 && i<6) equip(a,i);
                            local state=M.getState(a);
                            c.eq(state!=null && state.Riding?state.Record.Mount:"none",mounts[i],"mount "+ids[i]);
                            if (i>=2 && i<=5)
                            {
                                if (!F.isAirborne(a)) F.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                                F.Visuals.refreshActor(a);
                            }
                            else if (i<2) M.Visuals.refreshActor(a);
                            T.ensureVisible(a,a.getTile());
                            // Keep the close-up away from the fixed, screen-size overhead HUD.
                            // Translate the whole presentation rig; never move actors or alter combat tiles.
                            local ox=p>=3?(j==0?-325:325):0;
                            local oy=p>=3?208:0;
                            H.apply(a,i,zoom,p==2 && i<6,ox,oy);
                            c.eq(a.isAlliedWithPlayer(),p!=1,"facing "+ids[i]);
                        }
                        T.lightArena();
                        if (p==0) cam.zoomTo(1.03,2.0);
                        cam.setPos(focus.Pos);
                        ::Time.scheduleEvent(::TimeUnit.Real,1500,function(_)
                        {
                            try
                            {
                                c.eq(actors.len(),p>=3?2:8,"complete page "+page);
                                c.eq(zoom,p>=3?2.0:1.0,"capture scale "+page);
                                foreach (j,a in actors) inspect(a,first+j,page,zoom);
                                cam.setPos(focus.Pos);
                                T.logPair("screen_capture",{page=page});
                                ::Time.scheduleEvent(::TimeUnit.Real,2450,render,p+1);
                            }
                            catch(e) { c.ok(false,"inspect "+page+" "+e); finish(); }
                        },null);
                    }
                    catch(e) { c.ok(false,"render "+p+" "+e); finish(); }
                };
                ::Time.scheduleEvent(::TimeUnit.Real,1200,render,0);
            }, null, "tactical.desert");
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
