// Native combat callbacks first. Optional J registration is performed exactly once per unit.
// No sprite writes, visibility overrides or post-transition equipment refits in the probe.
local candidate = false; // WYVERN_CANDIDATE
local mod=::Hooks.register("z_tmp_cavalry_test_g175","1.0.0","Wyvern visual transitions");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    if(candidate) ::include("pale_sovereign/field_j_all");
    local T=::CavTest,S=::PaleSovereign,M=S.Mounts,F=S.Flight;
    local order=["spawn","reverse","land","air","hurt","phase2"];
    local list=["wild_wyvern_young","wild_wyvern","bp_flamewing_wyvern_boss","orc_sky_raider",
        "bgp_undead_wild_wyvern_young","bgp_undead_wild_wyvern","bgp_undead_bp_flamewing_wyvern_boss","orc_wyvern_rider"];
    T.registerGroup(mod,"g175",{
        Title="Wyverns at battle entry and on injury",Kind="world",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            T.CombatLockEnd=true;
            local enemy=::Const.Faction.Enemy,friendly=::Const.Faction.PlayerAnimals;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_175",[dummy],function(ts)
            {
                local c=T.newChecker(),actors=[],step=null,finished=false;
                local function finish()
                {
                    if(finished)return;
                    finished=true;
                    T.finishCase(1750,"test_1750_wyvern_stances",c);
                    T.CombatLockEnd=false;
                    step=null;
                    done(ts);
                }
                local function abort(e)
                {
                    c.ok(false,"wyvern probe "+e);
                    finish();
                }
                try
                {
                    local ar=T.prepareFlatArena(16,15),cx=ar.X+8,cy=ar.Y+7;
                    local focus=::Tactical.getTileSquare(cx,cy),cam=::Tactical.getCamera();
                    local ids=["socket","body","head","helmet","armor","injury","injury_body","body_blood",
                        "body_detail","head_detail","surcoat","wing","wings","tail","hair_back","detail","pale_fly_shadow"];
                    foreach (id in M.Visuals.AllMountSpriteIDs) if(ids.find(id)==null) ids.push(id);
                    local function inspect(u,page)
                    {
                        local a=u.Actor,key=u.Key;
                        c.ok(a.isAlive() && a.isPlacedOnMap(),"live "+key);
                        local t=a.getTile(),s=M.getState(a),riding=s!=null && s.Riding && s.Record!=null;
                        c.eq(riding,u.Riding,"riding "+key);
                        local air=F.isAirborne(a),phase=a.getFlags().has("pale_flamewing_phase2");
                        local body="",injury="",front="",head="",count=0;
                        foreach (id in ids)
                        {
                            if (!a.hasSprite(id))continue;
                            local sp=a.getSprite(id);
                            if (!sp.HasBrush || !sp.Visible || sp.Alpha<=0)continue;
                            local brush=sp.getBrush().Name,off=a.getSpriteOffset(id);
                            if(id=="body")body=brush;
                            if(id=="injury")injury=brush;
                            if(id=="head")head=brush;
                            if(id=="pale_mount_front")front=brush;
                            T.logPair("wyvern_layer",{key=key,page=page,id=id,brush=brush,flip=sp.isFlippedHorizontally(),
                                alpha=sp.Alpha,scale=sp.Scale,saturation=sp.Saturation,x=off==null?0:off.X,y=off==null?0:off.Y});
                            ++count;
                        }
                        T.logPair("wyvern_pose",{key=key,page=page,slot=u.Slot,actor=a.getID(),air=air,phase=phase,
                            raised=u.Raised,allied=a.isAlliedWithPlayer(),hp=a.getHitpointsPct(),layers=count,
                            mount=riding?s.Record.Mount:"none",body=body==""?"none":body,head=head==""?"none":head,
                            injury=injury==""?"none":injury,front=front==""?"none":front,
                            screenX=960+(t.Pos.X-focus.Pos.X)/1.03,screenY=540-(t.Pos.Y-focus.Pos.Y)/1.03});
                        c.ok(body!="","visible body "+key);
                        c.ok(a.hasSprite("socket") && a.getSprite("socket").HasBrush && a.getSprite("socket").Visible,
                            "visible pedestal "+key);
                        if(u.Riding)c.ok(front!="","mount front "+key);
                        if(page=="land")c.ok(!air,"grounded "+key);
                        if(page=="air")c.ok(air,"takeoff "+key);
                        if(page=="phase2" && u.Boss)c.ok(phase && !air,"boss grounded "+key);
                        if(!u.Riding)
                        {
                            c.eq(head,"","single body head "+key);
                            if(candidate)
                            {
                                c.ok(body.find("ja_")==0,"candidate survived "+page+" "+key);
                                c.ok(injury.find("wyvern")==null,"no stock full injury on candidate "+key);
                                if(u.Boss && phase)c.eq(body,"ja_bp_flamewing_wyvern_boss_p2_body","phase artwork "+key);
                            }
                            if(injury!="")
                            {
                                local baseLayer=a.getSprite("body"),wound=a.getSprite("injury");
                                c.eq(wound.isFlippedHorizontally(),baseLayer.isFlippedHorizontally(),"wound facing "+key);
                                c.ok(::fabs(wound.Scale-baseLayer.Scale)<0.001,"wound scale "+key);
                                c.ok(::fabs(wound.Saturation-baseLayer.Saturation)<0.001,"wound colour "+key);
                                c.ok(::fabs(a.getSpriteOffset("body").Y-a.getSpriteOffset("injury").Y)<0.1,"wound height "+key);
                            }
                        }
                    }
                    foreach(i,key in list)
                    {
                        local raised=key.find("bgp_undead_")==0,rider=i==3 || i==7;
                        local script="scripts/entity/tactical/"+(raised?"bgp_undead/":"enemies/")+key;
                        // Put the two ridden subjects one column farther from the wild group.
                        local a=T.spawnUnit(script,raised?friendly:enemy,cx-5+3*(i%4)+(rider?1:0),cy+(i<4?2:-2),false);
                        if(a==null)throw "failed spawn "+key;
                        if(rider)
                        {
                            local troop=clone dummy;
                            troop.Script <- script;
                            ::Tactical.Entities.setupEntity(a,troop);
                            if(!M.isMounted(a))a.onSpawned();
                        }
                        a.getSkills().update();
                        a.getSkills().onCombatStarted();
                        actors.push({Actor=a,Key=key,Slot=i,Raised=raised,Riding=rider,Boss=key.find("flamewing")!=null});
                    }
                    ::Tactical.setBlockedTileHighlightsVisibility(false);
                    cam.zoomTo(1.03,2.0);
                    step=function(n)
                    {
                        if(finished)return;
                        try
                        {
                            if(n>=order.len()){finish();return}
                            local page=order[n];
                            foreach(u in actors)
                            {
                                local a=u.Actor;
                                if(page=="spawn" && candidate)S.FieldJAll.apply(a,u.Key);
                                if(page=="reverse" && !u.Raised)a.setFaction(friendly);
                                if(page=="land")F.landActor(a,"active",null,0);
                                if(page=="air")
                                {
                                    if(!u.Raised)a.setFaction(enemy);
                                    F.enterAirborne(a,{Instant=false,IsTakeOff=true,CooldownTurns=0,Reason="takeoff"});
                                }
                                if(page=="hurt")
                                {
                                    a.setHitpoints((a.getHitpointsMax()*0.47).tointeger());
                                    a.onUpdateInjuryLayer();
                                    F.refreshWingInjury(a,true);
                                }
                                if(page=="phase2")
                                {
                                    if(u.Boss)
                                    {
                                        a.setHitpoints((a.getHitpointsMax()*0.36).tointeger());
                                        a.triggerEnragedPhase2();
                                    }
                                    else a.setHitpoints(a.getHitpointsMax());
                                    a.onUpdateInjuryLayer();
                                    F.refreshWingInjury(a,true);
                                }
                                T.ensureVisible(a,a.getTile());
                            }
                            T.lightArena();
                            cam.setPos(focus.Pos);
                            ::Tooltip.hide();
                            // Sample takeoff after the transient flight badge fades.
                            ::Time.scheduleEvent(::TimeUnit.Real,n==0?1600:(page=="air"?1450:850),function(_)
                            {
                                try
                                {
                                    foreach(u in actors)inspect(u,page);
                                    ::Tooltip.hide();
                                    T.logPair("screen_capture",{page=page});
                                    ::Time.scheduleEvent(::TimeUnit.Real,page=="land"?1050:1650,step,n+1);
                                }
                                catch(e){abort(e)}
                            },null);
                        }
                        catch(e){abort(e)}
                    };
                    // Keep the native entry pose until the capture backend has the first tactical frame.
                    ::Time.scheduleEvent(::TimeUnit.Real,11500,step,0);
                }
                catch(e){abort(e)}
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
