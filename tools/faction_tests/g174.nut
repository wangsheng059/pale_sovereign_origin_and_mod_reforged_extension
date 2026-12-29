// Review actual encounter scripts and their equipped sprites with the isolated launcher.
// j_all.py supplies the numbered pages and opts into the candidate artwork when requested.
local batches = []; // J_ALL_BATCHES
local explicitJ = false; // J_ALL_EXPLICIT
local keepEnemy = false; // J_ALL_ENEMY
local doubles = false; // J_ALL_DOUBLE
local compareLight = false; // J_ALL_LIGHTING
local closedRing = false; // J_ALL_RING
local mod = ::Hooks.register("z_tmp_cavalry_test_g174", "1.0.0", "Study J full roster");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
// The comparison reuses one live battle. It changes only the two weather
// uniforms. The clock, night penalties and actor properties stay untouched.
local function ambient(period)
{
    local weather=::Tactical.getWeather();
    weather.setAmbientLightingColor(::createColor(::Const.Tactical.AmbientLightingColor.Time[period]));
    weather.setAmbientLightingSaturation(::Const.Tactical.AmbientLightingSaturation.Time[period]);
}
if (compareLight)
{
    mod.hook("scripts/entity/tactical/tactical_entity_manager",function(q)
    {
        q.setupAmbience = @(__original) function(_worldTile)
        {
            ambient(::World.getTime().TimeOfDay);
        };
    });
}
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    if (explicitJ) ::include("pale_sovereign/field_j_all");
    local T=::CavTest, S=::PaleSovereign, M=S.Mounts, V=M.Visuals, F=S.Flight, H=S.FH;
    local function stage()
    {
        if (!compareLight) return T.prepareFlatArena(16,15);
        // Park campaign actors and clear foreground props around the subjects.
        // Keep the map's original grass terrain and surrounding scenery as in g172.
        local margin=T.Margin;
        T.Margin=0;
        local center=T.prepareFlatArena(1,1);
        T.Margin=margin;
        for (local dx=-6; dx<=6; ++dx)
            for (local dy=doubles?-7:-4; dy<=4; ++dy)
            {
                local tile=::Tactical.getTileSquare(center.X+dx,center.Y+dy);
                T.clearTile(tile);
                tile.Level=0;
            }
        T.Arena={X=center.X-8,Y=center.Y-7,W=16,H=15};
        T.revealArena(center.X,center.Y,13);
        T.lightArena();
        return T.Arena;
    }
    T.registerGroup(mod,"g174",{
        Title="Study J roster and neighbours", Kind="world", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            T.CombatLockEnd=true;
            local enemy=::Const.Faction.Enemy, pc=::Const.Faction.Player, friendly=::Const.Faction.PlayerAnimals;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_174",[dummy],function(ts)
            {
                local view=::Settings.getTempGameplaySettings();
                view.HighlightBlockedTiles=false;
                ::Tactical.setBlockedTileHighlightsVisibility(false);
                local ar=stage(), x=ar.X+8, y=ar.Y+7;
                local cam=::Tactical.getCamera(), focus=::Tactical.getTileSquare(x,y);
                local c=T.newChecker(), actors=[], shots=[], render=null, closed=false;
                local worldPeriod=::World.getTime().TimeOfDay;
                if (compareLight) c.ok(::World.getTime().IsDaytime,"daylight baseline");
                F.Visuals.isBobAllowed=function(){return false;};

                local function finish()
                {
                    if (closed) return;
                    closed=true;
                    if (compareLight) ambient(worldPeriod);
                    T.finishCase(1740,"test_1740_full_roster",c);
                    render=null;
                    T.CombatLockEnd=false;
                    done(ts);
                }
                local function requireOK(ok,msg)
                {
                    c.ok(ok,msg);
                    if (!ok) throw msg;
                }
                local function mounted(a)
                {
                    local st=M.getState(a);
                    return st!=null && st.Riding && st.Record!=null ? st.Record.Mount : "none";
                }
                local function player(a,r)
                {
                    if (r.kind=="hire")
                    {
                        local def=H.Hires[r.role];
                        a.setStartValuesEx([r.role+"_background"],false);
                        H.fitGoblin(a,r.role);
                        H.give(a,"armor/fh_"+def.Armor,false,false);
                        H.give(a,"helmets/fh_goblin_cap",false,false);
                        foreach (id in def.Gear) H.give(a,id,false,false);
                        H.skinGoblin(a);
                        c.ok(S.isGoblinBrother(a),"goblin hire "+r.key);
                    }
                    else
                    {
                        a.setStartValuesEx(["militia_background"],false);
                        T.equipLoadout(a,"scripts/items/weapons/arming_sword",null,
                            "scripts/items/armor/leather_lamellar","scripts/items/helmets/nasal_helmet");
                    }
                    if (r.mount=="") return;
                    H.giveSkill(a,"perks/perk_pale_mounted_combat");
                    local rec=M.newRecord(r.mount,{Source="test",Variant=0,Champ=false,FactoryGiven=true,SkipTraits=true});
                    if (r.armor!="")
                    {
                        requireOK(M.checkArmor(r.mount,r.armor)==null,"invalid equipment "+r.key);
                        requireOK(M.putArmor(rec,M.newArmorRecord(r.armor,{Source="test"})),"barding "+r.key);
                    }
                    local st=M.attach(a,rec);
                    requireOK(st!=null && st.Riding,"trial mount "+r.key);
                }
                local function troop(r)
                {
                    if (r.kind=="guard")
                    {
                        local hub=H.hubs(r.hub)[0];
                        local unit=H.unit(hub,r.role,r.mount,false);
                        local t=H.troop(hub,unit,enemy);
                        c.eq(t.Script,r.path,"resolved commander "+r.key);
                        // resolveUnit chooses different mounts based on the campaign's supply
                        // and air settings. Stage the requested profile without mutating a hub.
                        t.FH_Profile.Mount=r.mount;
                        t.FH_Profile.Armor=r.mount in H.Barding ? H.Barding[r.mount] : "";
                        return t;
                    }
                    local t=clone ::Const.World.Spawn.Troops[r.troop];
                    t.Faction <- enemy;
                    t.Variant <- 0;
                    t.Script <- r.path;
                    return t;
                }
                local function spawn(r,px,py)
                {
                    local bro=r.kind=="hire" || r.kind=="trial";
                    local dead=r.kind=="pet" || r.kind=="raised";
                    local spec=bro || dead || r.kind=="beast" ? null : troop(r);
                    local path=spec==null?r.path:spec.Script;
                    T.logPair("field_spawn",{key=r.key,script=path,kind=r.kind});
                    local a=T.spawnUnit(path,bro?pc:(dead?friendly:enemy),px,py,false);
                    requireOK(a!=null && a.isAlive() && a.isPlacedOnMap(),"spawn "+r.key);
                    if (bro) player(a,r);
                    if (spec!=null)
                    {
                        if (r.kind=="rider") a.attachFlightMountIfNeeded();
                        ::Tactical.Entities.setupEntity(a,spec);
                    }
                    // Reference only: compare the face itself without crest or ear guards.
                    if (!explicitJ && r.key.find("bare_goblin_")==0)
                    {
                        local gear=a.getItems(), helm=gear.getItemAtSlot(::Const.ItemSlot.Head);
                        if (helm!=null && helm!=-1) gear.unequip(helm);
                        local remaining=gear.getItemAtSlot(::Const.ItemSlot.Head);
                        c.ok(remaining==null || remaining==-1,"bare face "+r.key);
                    }
                    // Reproduce the two-handed silhouettes that previously covered the pegasus' eyes.
                    if (compareLight && (r.role=="pale_crusader_paladin_exemplar" || r.role=="pale_crusader_oathbringer"))
                    {
                        local bag=a.getItems(), hammer=r.role=="pale_crusader_paladin_exemplar";
                        foreach(slot in [::Const.ItemSlot.Mainhand,::Const.ItemSlot.Offhand])
                        {
                            local current=bag.getItemAtSlot(slot);
                            if (current!=null) bag.unequip(current);
                        }
                        local item=::new("scripts/items/weapons/pale_crusader_"+(hammer?"great_hammer":"greatsword"));
                        bag.equip(item);
                        requireOK(bag.getItemAtSlot(::Const.ItemSlot.Mainhand)!=null,"two handed pose "+r.key);
                    }
                    a.getSkills().update();
                    a.getSkills().onCombatStarted();
                    local autoAir=F.isAirborne(a);
                    if (!bro && !dead && !keepEnemy) a.setFaction(friendly);
                    return {Actor=a,ID=a.getID(),Spec=r,Path=path,AutoAir=autoAir,
                        Initial=mounted(a),Before=null,Restore=[],Col=px,Row=py,AirAssist=false};
                }
                local function pose(u)
                {
                    local a=u.Actor, mount=mounted(a);
                    if (mount!="none" && F.isFlyingMount(mount))
                    {
                        if (!F.isAirborne(a))
                        {
                            u.AirAssist=true;
                            F.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                        }
                        F.Visuals.refreshActor(a);
                        c.ok(F.isAirborne(a),"flight stance "+u.Spec.key);
                    }
                    else if (mount!="none") V.refreshActor(a);
                    if (explicitJ) S.FieldJAll.apply(a,u.Spec.key);
                    T.ensureVisible(a,a.getTile());
                }
                local function removeActors()
                {
                    foreach (u in actors)
                    {
                        local a=u.Actor;
                        if (a==null || ::MSU.isNull(a) || !a.isAlive() || a.isDying()) continue;
                        if (M.isMounted(a)) M.detach(a);
                        T.despawnUnit(a);
                    }
                    actors.clear();
                    T.despawnLeftovers();
                }
                // Read every known body and gear slot only once, including non-rider details.
                local ids=[];
                foreach (list in [V.RiderBodyLayers,V.ArmsLayers,V.ShieldLayers,V.AllMountSpriteIDs,V.SocketLayers,
                    ["miniboss","pale_fly_shadow","pale_mount_canvas","pale_fly_canvas","wings","wing","tail","detail","hair_back"]])
                    foreach (id in list) if (ids.find(id)==null) ids.push(id);
                local function collect(a)
                {
                    local out=[];
                    foreach (id in ids)
                    {
                        if (!a.hasSprite(id)) continue;
                        local sp=a.getSprite(id);
                        if (!sp.Visible || !sp.HasBrush || sp.Alpha<=0) continue;
                        local d=a.getSpriteOffset(id);
                        out.push({ID=id,Brush=sp.getBrush().Name,Scale=sp.Scale,X=d==null?0:d.X,Y=d==null?0:d.Y,
                            Flip=sp.isFlippedHorizontally()?1:0});
                    }
                    return out;
                }
                local function reposition(u,k,dx,dy)
                {
                    local a=u.Actor;
                    foreach (s in u.Restore)
                    {
                        a.getSprite(s.ID).Scale=s.Scale*k;
                        a.setSpriteOffset(s.ID,::createVec(dx+s.X*k,dy+s.Y*k));
                    }
                    local v=V.getVis(a);
                    if (v!=null && v.Active) v.AppliedBodyScale=V.getBodyScale(a);
                    a.setDirty(true);
                }
                local function inspect(shot,i)
                {
                    local u=actors[i], a=u.Actor, r=u.Spec;
                    requireOK(a!=null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap(),"actor "+r.key);
                    local tile=a.getTile(), key=r.key, page=shot.Name, mid=mounted(a);
                    c.eq(a.getID(),u.ID,"same actor "+key);
                    if (compareLight)
                    {
                        local gear=a.getItems(), state=M.getState(a);
                        local equipped={};
                        foreach (slot in ["Mainhand","Offhand","Head","Body"])
                        {
                            local item=gear==null?null:gear.getItemAtSlot(::Const.ItemSlot[slot]);
                            equipped[slot] <- item==null || item==-1?"none":item.getID();
                        }
                        equipped.Barding <- mid=="none" || state.Record.Armor==null?"none":state.Record.Armor;
                        equipped.NightEffect <- a.getSkills().hasSkill("special.night");
                        if (shot.Mode=="normal") u.Equipment <- clone equipped;
                        else foreach (slot,value in equipped) c.eq(value,u.Equipment[slot],"equipment "+slot+" "+key);
                        equipped.page <- page;
                        equipped.key <- key;
                        T.logPair("field_loadout",equipped);
                    }
                    c.eq(tile.SquareCoords.X,u.Col,"column "+key);
                    c.eq(tile.SquareCoords.Y,u.Row,"row "+key);
                    c.eq(mid,r.mount==""?"none":r.mount,"live mount "+key);
                    if (shot.Mode=="adjacent" && i>0)
                        c.eq(tile.getDistanceTo(actors[i-1].Actor.getTile()),1,"neighbour "+key);
                    local x0=960+(tile.Pos.X-focus.Pos.X)/1.03;
                    local y0=540-(tile.Pos.Y-focus.Pos.Y)/1.03;
                    local out={page=page,key=key,actor=u.ID,slot=i-shot.First,role=r.role,script=u.Path,kind=r.kind,
                        autoAir=u.AutoAir,air=F.isAirborne(a),assisted=u.AirAssist,allied=a.isAlliedWithPlayer(),mount=mid,
                        initial=u.Initial,col=u.Col,row=u.Row,tile=tile.ID,worldX=tile.Pos.X,worldY=tile.Pos.Y,focusX=focus.Pos.X,
                        focusY=focus.Pos.Y,screenX=x0,screenY=y0,zoom=shot.Zoom};
                    if (shot.Zoom==2)
                    {
                        out.screenX=960+(i-shot.First-(shot.Count-1)*0.5)*430;
                        out.screenY=575;
                    }
                    local layers=collect(a), visible={}, parts="", segment=0, artwork=0;
                    foreach (s in layers)
                    {
                        visible[s.ID] <- s;
                        if (s.Brush.find("ja_")==0 || s.Brush.find("j7_")==0) ++artwork;
                        local value=s.ID+":"+s.Brush+":"+s.Scale+":"+s.X+":"+s.Y+":"+s.Flip;
                        if (parts.len()+value.len()>640)
                        {
                            T.logPair("field_layers",{page=page,key=key,segment=segment,parts=parts});
                            ++segment;
                            parts="";
                        }
                        parts+=(parts==""?"":",")+value;
                    }
                    if (parts!="") T.logPair("field_layers",{page=page,key=key,segment=segment,parts=parts});
                    out.layers <- layers.len();
                    out.artwork <- artwork;
                    if (explicitJ) c.ok(artwork>0,"missing candidate art "+page+" "+key);
                    foreach (name,id in {body="body",head="head",front="pale_mount_front",back="pale_mount_back",
                        saddle="pale_mount_saddle",socket="socket",weapon="arms_icon",shield="shield_icon"})
                    {
                        local s=id in visible?visible[id]:null;
                        out[name] <- s==null?"none":s.Brush;
                        out[name+"X"] <- s==null?0:s.X;
                        out[name+"Y"] <- s==null?0:s.Y;
                        out[name+"Scale"] <- s==null?0:s.Scale;
                    }
                    // Long member names can overrun one client log line. The segmented
                    // layer records retain the full geometry for every sprite.
                    local summary=clone out;
                    foreach (id in ["head","saddle","back","weapon","shield"])
                    {
                        delete summary[id+"X"];
                        delete summary[id+"Y"];
                        delete summary[id+"Scale"];
                    }
                    T.logPair("field_pose",summary);
                    c.ok(layers.len()>1,"visible layers "+key);
                    c.ok(out.socket!="none","pedestal "+key);
                    if (shot.Mode=="normal")
                    {
                        u.Before=out;
                        u.Sprites <- layers;
                    }
                    else
                    {
                        if (shot.Mode=="night")
                        {
                            c.eq(tile.ID,u.Before.tile,"same lighting tile "+key);
                            c.eq(out.screenX,u.Before.screenX,"same lighting x "+key);
                            c.eq(out.screenY,u.Before.screenY,"same lighting y "+key);
                        }
                        if (compareLight && shot.Zoom==1)
                        {
                            c.eq(layers.len(),u.Sprites.len(),"layer count "+key);
                            foreach (s in u.Sprites)
                            {
                                if (!c.ok(s.ID in visible,"retained "+s.ID+" "+key)) continue;
                                local now=visible[s.ID];
                                c.eq(now.Brush,s.Brush,"brush "+s.ID+" "+key);
                                c.eq(now.Flip,s.Flip,"facing "+s.ID+" "+key);
                                c.approx(now.Scale,s.Scale,0.003,"layer scale "+s.ID+" "+key);
                                c.approx(now.X,s.X,0.1,"layer x "+s.ID+" "+key);
                                c.approx(now.Y,s.Y,0.1,"layer y "+s.ID+" "+key);
                            }
                        }
                        c.eq(mid,u.Before.mount,"unchanged mount "+key);
                        foreach (id in ["body","head","front","back","saddle","weapon","shield","socket"])
                        {
                            c.eq(out[id],u.Before[id],"same "+id+" "+key);
                            c.approx(out[id+"Scale"],u.Before[id+"Scale"]*shot.Zoom,0.003,"scale "+id+" "+key);
                            if (shot.Zoom==1)
                            {
                                c.approx(out[id+"X"],u.Before[id+"X"],0.1,"seat x "+id+" "+key);
                                c.approx(out[id+"Y"],u.Before[id+"Y"],0.1,"seat y "+id+" "+key);
                            }
                        }
                        if (explicitJ)
                        {
                            foreach (s in u.Art)
                                c.ok(s.ID in visible && s.Brush==visible[s.ID].Brush,"candidate layer reverted "+s.ID+" "+key);
                        }
                    }
                    if (shot.Mode=="normal") u.Art <- layers.filter(@(j,s) s.Brush.find("ja_")==0 || s.Brush.find("j7_")==0);
                }
                foreach (b,list in batches)
                {
                    local count=list.len(), num=b+1, suffix=(num<10?"0":"")+num;
                    foreach (mode in (compareLight?["normal","night","adjacent"]:["normal","adjacent"]))
                        shots.push({Name=mode+"_"+suffix,Mode=mode,First=0,Count=count,Zoom=1,Batch=b});
                    if (doubles)
                        for(local i=0;i<count;i+=4)
                            shots.push({Name="double_"+suffix+"_0"+(1+i/4),Mode="double",First=i,
                                Count=::Math.min(4,count-i),Zoom=2,Batch=b});
                }
                render=function(p)
                {
                    if (closed) return;
                    try
                    {
                        foreach (u in actors)
                        {
                            if (u.Restore.len()==0) continue;
                            reposition(u,1.0,0,0);
                            u.Restore.clear();
                        }
                        if (p>=shots.len())
                        {
                            removeActors();
                            finish();
                            return;
                        }
                        local shot=shots[p], list=batches[shot.Batch];
                        ::Tooltip.hide();
                        // The origin introduction can finish opening after the tactical
                        // scene has started. Do not take a picture through that dialog.
                        if(world.m.EventScreen!=null && world.m.EventScreen.isVisible())
                            world.m.EventScreen.hide();
                        if (compareLight)
                        {
                            local nightSample=shot.Mode=="night";
                            local period=nightSample?::Const.World.TimeOfDay.Night:worldPeriod;
                            ambient(period);
                            c.eq(::World.getTime().TimeOfDay,worldPeriod,"unchanged world clock");
                            c.eq(F.isNightBattle(),false,"no night gameplay effects");
                            T.logPair("field_light",{page=shot.Name,comparison=true,nightSample=nightSample,
                                worldPeriod=worldPeriod,period=period,gameplayNight=F.isNightBattle(),
                                light=::Const.Tactical.AmbientLightingColor.Time[period],
                                saturation=::Const.Tactical.AmbientLightingSaturation.Time[period]});
                        }
                        if (shot.Mode=="normal")
                        {
                            removeActors();
                            foreach (i,r in list)
                            {
                                local px=x+2*(i%5)-4, py=y+(i<5?2:-2);
                                // Leave an open central aisle under the cursor without moving the mouse.
                                if (compareLight && px>=x) ++px;
                                local u=spawn(r,px,py);
                                // An overweight random outfit legitimately produces an infantryman.
                                // Only retry that case. Keep the same script, normal ride checks and
                                // equipment rolls, and never replace an actor between captured views.
                                for(local attempt=1;r.kind=="mounted" && u.Initial=="none" && attempt<=6;attempt++)
                                {
                                    local cand=u.Actor.m.PaleMountCandidate;
                                    if(cand==null || !cand.Rejected || cand.Mount!=r.mount)break;
                                    local eligibility=M.checkRide(u.Actor,r.mount);
                                    if(!M.getEffectiveMountProps(r.mount).LimitWeight || eligibility.Weight<=M.WeightLimit)break;
                                    T.logPair("field_overweight",{key=r.key,attempt=attempt,
                                        weight=eligibility.Weight,limit=M.WeightLimit});
                                    T.despawnUnit(u.Actor);
                                    u=spawn(r,px,py);
                                }
                                actors.push(u);
                            }
                        }
                        else if (shot.Mode=="adjacent" || (shot.Mode=="double" && shot.First==0))
                        {
                            // Both destinations use a fresh row so teleports cannot collide.
                            foreach (i,u in actors)
                            {
                                // Leave the centre cursor on clear ground below the adjacent row.
                                local px=x+i-list.len()/2, py=shot.Mode=="adjacent"?y+1:y-7;
                                if(closedRing && shot.Mode=="adjacent")
                                {
                                    local center=::Tactical.getTileSquare(x,y);
                                    local dest=i==0?center:center.getNextTile(i-1);
                                    px=dest.SquareCoords.X;
                                    py=dest.SquareCoords.Y;
                                }
                                requireOK(T.placeAt(u.Actor,px,py)!=null,"place "+u.Spec.key);
                                if(closedRing && i>0)
                                    c.eq(u.Actor.getTile().getDistanceTo(actors[0].Actor.getTile()),1,"adjacent to centre "+u.Spec.key);
                                u.Col=px;
                                u.Row=py;
                            }
                        }
                        if (p==0) cam.zoomTo(1.03,2.0);
                        cam.setPos(focus.Pos);
                        local delay=compareLight && shot.Mode=="normal"?1320:720;
                        ::Time.scheduleEvent(::TimeUnit.Real,delay,function(_)
                        {
                            try
                            {
                                for (local i=shot.First;i<shot.First+shot.Count;++i)
                                {
                                    local u=actors[i];
                                    if (shot.Mode!="night") pose(u);
                                    if (shot.Zoom==2)
                                    {
                                        // Park the bars off screen, then render the same rig at twice its field scale.
                                        local tile=u.Actor.getTile();
                                        local dx=focus.Pos.X-tile.Pos.X+(i-shot.First-(shot.Count-1)*0.5)*430*1.03;
                                        local dy=focus.Pos.Y-tile.Pos.Y-35*1.03;
                                        u.Restore=collect(u.Actor);
                                        reposition(u,2.0,dx,dy);
                                    }
                                }
                                ::Tooltip.hide();
                                T.lightArena();
                                cam.setPos(focus.Pos);
                                ::Time.scheduleEvent(::TimeUnit.Real,1220,function(_)
                                {
                                    try
                                    {
                                        for (local j=shot.First;j<shot.First+shot.Count;++j) inspect(shot,j);
                                        cam.setPos(focus.Pos);
                                        ::Tooltip.hide();
                                        T.logPair("screen_capture",{page=shot.Name});
                                        ::Time.scheduleEvent(::TimeUnit.Real,2500,render,p+1);
                                    }
                                    catch(e){ c.ok(false,"capture "+shot.Name+" "+e); finish(); }
                                },null);
                            }
                            catch(e){ c.ok(false,"pose "+shot.Name+" "+e); finish(); }
                        },null);
                    }
                    catch(e){ c.ok(false,"roster page "+p+" "+e); finish(); }
                };
                requireOK(shots.len()>0,"generate g174 with j_all.py");
                ::Time.scheduleEvent(::TimeUnit.Real,13500,render,0);
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
