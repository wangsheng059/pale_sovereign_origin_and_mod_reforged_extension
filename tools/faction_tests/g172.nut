// Study J. The isolated launcher selects the scene before group registration.
local scene = "plains";
local forest = scene=="forest";
local night = scene=="night";
local terrain = forest ? "tactical.forest" : "tactical.plains";
local mod = ::Hooks.register("z_tmp_cavalry_test_g172", "1.0.0", "Study J field lighting");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

// Reproduce the engine's clear-weather branch. The world clock controls the
// actual lighting, night penalties and origin state. No screen filters.
local lighting = { Time = -1, Color = "unset", Saturation = 0.0 };
mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.setupAmbience = @(__original) function(_worldTile)
    {
        local time = ::World.getTime().TimeOfDay;
        lighting.Time = time;
        lighting.Color = ::Const.Tactical.AmbientLightingColor.Time[time];
        lighting.Saturation = ::Const.Tactical.AmbientLightingSaturation.Time[time];
        local weather = ::Tactical.getWeather();
        weather.setAmbientLightingColor(::createColor(lighting.Color));
        weather.setAmbientLightingSaturation(lighting.Saturation);
    };
});

mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    ::include("pale_sovereign/field_study_j");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts, F = S.Flight, H = S.FieldStudyJ;

    local function stage(c)
    {
        // The built-in parking routine can be used with zero margin. Retain
        // the surrounding forest and its actual ground, clearing only the
        // small central glade occupied by the five subjects and their wings.
        local margin = T.Margin;
        T.Margin = 0;
        local ar = T.prepareFlatArena(1,1);
        T.Margin = margin;
        local x = ar.X, y = ar.Y, objects = 0;
        for (local dx=-8; dx<=8; ++dx)
            for (local dy=-5; dy<=7; ++dy)
            {
                if (!::Tactical.isValidTileSquare(x+dx,y+dy)) continue;
                local tile = ::Tactical.getTileSquare(x+dx,y+dy);
                local band = dy>=-3 && dy<=5 && ::Math.abs(dx)<=(dy< -1?3:5);
                if (band)
                {
                    T.clearTile(tile);
                    tile.Level = 0;
                }
                else if (!tile.IsEmpty && !tile.IsOccupiedByActor) ++objects;
            }
        T.Arena = { X=x-7, Y=y-5, W=15, H=12 };
        T.revealArena(x,y,11);
        T.lightArena();
        if (forest) c.ok(objects>0,"forest scenery around subjects");
        return {X=x,Y=y,Scenery=objects};
    }
    T.registerGroup(mod,"g172",{
        Title = "Study J terrain and scale", Kind = "world", Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local enemy = ::Const.Faction.Enemy, friendly = ::Const.Faction.PlayerAnimals;
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            local function shoot(ts)
            {
                // Session-local display flags only. Do not save the player's options.
                local view = ::Settings.getTempGameplaySettings();
                view.HighlightBlockedTiles = false;
                view.HideTrees = false;
                ::Tactical.setBlockedTileHighlightsVisibility(false);
                try
                {
                    local ob = ts.m.TacticalScreen.getTopbarOptionsModule();
                    ob.setToggleHighlightBlockedTilesListenerButtonState(false);
                    ob.setToggleTreesButtonState(true);
                }
                catch (ignored) {}
                local c = T.newChecker(), cam = ::Tactical.getCamera();
                local ar = stage(c), x = ar.X, y = ar.Y;
                local now = ::World.getTime();
                local props = ts.getStrategicProperties();
                c.eq(props.TerrainTemplate,terrain,"native terrain");
                c.eq(now.IsDaytime,!night,"actual world day/night");
                c.eq(lighting.Time,now.TimeOfDay,"native lighting time");
                c.eq(F.isNightBattle(),night,"flight night state");
                if (night) c.eq(now.TimeOfDay,::Const.World.TimeOfDay.Night,"night period");
                T.logPair("field_light",{scene=scene,terrain=props.TerrainTemplate,hour=now.Hours,
                    minute=now.Minutes,daytime=now.IsDaytime,period=now.TimeOfDay,light=lighting.Color,
                    saturation=lighting.Saturation,night=F.isNightBattle(),scenery=ar.Scenery,
                    hideTrees=view.HideTrees,blocked=view.HighlightBlockedTiles});
                local ids = [null,"knight",null,"noble_gryphon_knight","orc_wyvern_rider",null,
                    "wild_giant_spider","noble_citadel_marshal_boss"];
                local mounts = [null,"knight_warhorse",null,"royal_gryphon","wyvern_tamed",null,"none","none"];
                local roster = [1,3,4,7,6], cols = [-4,0,4,-2,2];
                local pages = ["normal"];
                if (scene=="plains") pages.push("grid");
                pages.extend(["control","detail"]);
                if (scene=="plains") pages.extend(["mirror","equip","adjacent"]);
                local start = pages.len();
                pages.extend(["double_02_04","double_05_08","double_07"]);
                local actors = [], controls = {}, render = null;
                local marked = {};
                local function clearGrid()
                {
                    foreach (key,tile in marked) tile.clear(::Const.Tactical.DetailFlag.SpecialOverlay);
                    marked.clear();
                }
                local function markGrid()
                {
                    if (!::doesBrushExist("zone_selection_overlay")) throw "native hex brush missing";
                    foreach (j,a in actors)
                    {
                        local t = a.getTile(), neighbours = 0;
                        for (local d=0; d<6; ++d)
                        {
                            if (!t.hasNextTile(d)) continue;
                            local n = t.getNextTile(d);
                            // The native tile detail survives cursor changes until explicitly cleared.
                            if (!(n.ID in marked))
                            {
                                n.spawnDetail("zone_selection_overlay",::Const.Tactical.DetailFlag.SpecialOverlay,false,true);
                                marked[n.ID] <- n;
                            }
                            ++neighbours;
                            T.logPair("field_hex",{page="grid",slot=roster[j],direction=d,
                                center=t.ID,centerX=t.Pos.X,centerY=t.Pos.Y,neighbor=n.ID,
                                x=n.Pos.X,y=n.Pos.Y,dx=n.Pos.X-t.Pos.X,dy=n.Pos.Y-t.Pos.Y,
                                col=n.SquareCoords.X,row=n.SquareCoords.Y,level=n.Level});
                        }
                        c.eq(neighbours,6,"full hex ring "+roster[j]);
                    }
                }
                F.Visuals.isBobAllowed = function() { return false; };
                local function finish()
                {
                    clearGrid();
                    T.finishCase(1720,"test_1720_study_j_field",c);
                    render = null;
                    T.CombatLockEnd = false;
                    done(ts);
                }
                local function spawn(i,px,py)
                {
                    local kind = i==1 ? "Knight" : "BanditThug";
                    local t = clone ::Const.World.Spawn.Troops[kind];
                    t.Script <- i==1 ? M.Enemies.mountedScriptOf(ids[i],mounts[i]) : "scripts/entity/tactical/enemies/"+ids[i];
                    t.Faction <- enemy;
                    t.Variant <- 0;
                    local a = T.spawnUnit(t.Script,enemy,px,py,false);
                    if (i==3 || i==4) a.attachFlightMountIfNeeded();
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
                local function inspect(a,i,page,zoom,col,row)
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
                        c.eq(name.find("_control")!=null,page=="control" && i<=6,"colour comparison "+id);
                        local hand = id=="arms_icon" || id=="shield_icon";
                        c.eq(name.find("j7_")==0,!(swap && hand),ids[i]+" brush "+id+" "+name);
                        c.approx(spr.Scale,0.94*zoom,0.001,ids[i]+" study scale "+id);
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

                    local tile = a.getTile();
                    c.eq(tile.SquareCoords.X,col,"actual column "+ids[i]);
                    c.eq(tile.SquareCoords.Y,row,"actual row "+ids[i]);
                    local cx = zoom==1.0 ? 0 : (i==6?339:(i==1 || i==4?-325:325));
                    local cy = (page=="normal" || page=="grid" || page=="adjacent") ? 0 : 208;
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
                    local penalty = a.getSkills().hasSkill("special.night");
                    if (i==1) c.eq(penalty,night,"knight night effect");
                    T.logPair("field_art",{page=page,penalty=penalty,slot=i,id=ids[i],mount=mounts[i],layers=count,zoom=zoom,parts=fields,
                        col=tile.SquareCoords.X,row=tile.SquareCoords.Y,worldX=tile.Pos.X,worldY=tile.Pos.Y,tile=tile.ID,
                        socket=baseSprite.getBrush().Name,socketScale=baseSprite.Scale,socketX=off.X,socketY=off.Y});
                }
                render = function(p)
                {
                    try
                    {
                        if (p==pages.len()) { finish(); return; }
                        local page = pages[p];
                        clearGrid();
                        local adjacent = page=="adjacent";
                        local atTile = page=="normal" || page=="grid" || adjacent;
                        local focus = ::Tactical.getTileSquare(x,atTile?y:y+3);
                        local first = 0;
                        local zoom = 1.0;
                        local count = roster.len();
                        if (p>=start)
                        {
                            first = 2*(p-start);
                            zoom = 2.0;
                            count = ::Math.min(2,roster.len()-first);
                        }
                        if (adjacent || p>=start)
                        {
                            foreach (a in actors) { H.release(a); if (M.isMounted(a)) M.detach(a); T.despawnUnit(a); }
                            actors.clear();
                        }
                        local positions = [];
                        for (local j=0; j<count; ++j)
                        {
                            local i = roster[first+j];
                            local px = x+(adjacent?j-2:(p>=start?(count==1?-3:2*j-1):cols[j]));
                            local py = y+(adjacent || p>=start?0:(j<3?2:-2));
                            positions.push({X=px,Y=py});
                            if (p==0 || adjacent || p>=start) actors.push(spawn(i,px,py));
                            local a = actors[j];
                            H.release(a);
                            a.setFaction(page=="mirror"?enemy:friendly);
                            if (page=="equip" && i<6) equip(a,i);
                            local state = M.getState(a);
                            c.eq(state!=null && state.Riding?state.Record.Mount:"none",mounts[i],"mount "+ids[i]);
                            if (i==3 || i==4)
                            {
                                if (!F.isAirborne(a)) F.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                                F.Visuals.refreshActor(a);
                            }
                            else if (i==1) M.Visuals.refreshActor(a);
                            T.ensureVisible(a,a.getTile());
                            local ox = p>=start?(count==1?339:(j==0?-325:325)):0;
                            local oy = atTile?0:208;
                            H.apply(a,i,zoom,page=="equip" && i<6,ox,oy,page=="control");
                            c.eq(a.isAlliedWithPlayer(),page!="mirror","facing "+ids[i]);
                        }
                        if (page=="grid") markGrid();
                        T.lightArena();
                        if (p==0) cam.zoomTo(1.03,2.0);
                        cam.setPos(focus.Pos);
                        ::Time.scheduleEvent(::TimeUnit.Real,1500,function(_)
                        {
                            try
                            {
                                c.eq(actors.len(),count,"complete page "+page);
                                c.eq(zoom,p>=start?2.0:1.0,"capture scale "+page);
                                foreach (j,a in actors)
                                {
                                    inspect(a,roster[first+j],page,zoom,positions[j].X,positions[j].Y);
                                    if (adjacent && j>0) c.eq(a.getTile().getDistanceTo(actors[j-1].getTile()),1,"adjacent pair "+j);
                                }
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
            }

            // Let the isolated campaign's actual world clock reach the requested
            // period before loading the tactical map. Never override getTime.
            local waitClock = null;
            local deadline = ::Time.getRealTimeF()+55.0;
            waitClock = function(_)
            {
                try
                {
                    local clock = ::World.getTime();
                    local ready = night ? (!clock.IsDaytime && clock.TimeOfDay==::Const.World.TimeOfDay.Night) : clock.IsDaytime;
                    if (ready)
                    {
                        waitClock = null;
                        ::World.setSpeedMult(1.0);
                        world.setPause(true);
                        T.logPair("field_start",{scene=scene,hour=clock.Hours,minute=clock.Minutes,
                            daylight=clock.IsDaytime,period=clock.TimeOfDay});
                        T.startFlatCombat(world,"FH_Check_172",[dummy],shoot,null,terrain);
                        return;
                    }
                    if (::Time.getRealTimeF()>deadline) throw "world clock did not reach "+scene+" at "+clock.Hours;
                    if (world.m.EventScreen!=null && world.m.EventScreen.isVisible())
                    {
                        if (!world.m.EventScreen.isAnimating()) world.m.EventScreen.onButtonPressed(0);
                    }
                    else
                    {
                        world.setPause(false);
                        ::World.setSpeedMult(18.0);
                    }
                    ::Time.scheduleEvent(::TimeUnit.Real,120,waitClock,null);
                }
                catch (e)
                {
                    waitClock = null;
                    T.fail(1720,"test_1720_clock",""+e);
                    done(null);
                }
            };
            waitClock(null);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
