// Temporary tactical scale proof. No changes to actors outside this test arena.
local mod = ::Hooks.register("z_tmp_cavalry_test_g170", "1.0.0", "Mounted scale comparison");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign;
    T.registerGroup(mod,"g170",{
        Title = "Scale comparison", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local M = S.Mounts, V = M.Visuals, enemy = ::Const.Faction.Enemy;
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_170",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local c = T.newChecker(), cam = ::Tactical.getCamera(), center = ::Tactical.getTileSquare(x+5,y+2);
                local rows = [
                    "noble_pegasus_knight","noble_gryphon_knight","goblin_bat_rider","orc_wyvern_rider","orc_sky_raider",
                    ["Knight","knight","knight_warhorse"],["OrcWarrior","orc_warrior","war_boar"],["BanditRaider","bandit_raider","warhorse"],
                    ["Conscript","southern_eagle_archer","golden_eagle"],"noble_pegasus_scout",
                    ["Knight","knight",null],["OrcWarrior","orc_warrior",null],["BanditThug","bandit_thug",null],
                    ["Conscript","conscript",null],["BanditRaider","bandit_raider",null]
                ];
                // Freeze the idle bob in the probe so that every exposure uses one pose.
                S.Flight.Visuals.isBobAllowed = function() { return false; };
                local layers = [], fixed = [], actors = [], render = null, steps = [100,94,94,94,90,90,94,94,94,94,94,94,94], rises = [0,0,4,7,0,6,10,14,"prior","chest","limit","back","fit"];
                // Follow the order of rows above. The last five foot soldiers stay at +4.
                local seats = {
                    prior = [4,4,4,4,4,7,7,7,4,4],
                    chest = [7,8,10,10,12,14,15,13,7,7],
                    limit = [12,13,16,16,18,20,21,19,12,12],
                    back = [7,8,10,9,10,12,15,13,7,7],
                    fit = [7,7,9,8,9,13,15,13,7,7]
                };
                // Never add the character lift to a mount or its equipment.
                local function lift(s,rise)
                {
                    if (!s.Person) return 0;
                    if (typeof rise=="string")
                    {
                        if (s.Index>=10) return 4;
                        local rank=seats[rise][s.Index];
                        if (rise=="fit" && s.Actor.hasSprite("helmet"))
                        {
                            local hat=s.Actor.getSprite("helmet");
                            if (hat.HasBrush && hat.Visible && hat.getBrush().Name.find("faction_helmet_")==0)
                                rank=::Math.min(6,rank);
                        }
                        return rank;
                    }
                    return rise>=10 && s.Index>=10 ? 4 : rise;
                }
                // Test whether a little rearward travel clears the actual wyvern neck without raising helmets.
                local function rear(s,rise)
                {
                    if (!s.Person || (rise!="back" && rise!="fit") || (s.Index!=3 && s.Index!=4)) return 0;
                    local delta=rise=="fit"?5:7;
                    return s.Actor.isAlliedWithPlayer()?-delta:delta;
                }
                local finish = function()
                {
                    T.finishCase(1700,"test_1700_scale_gallery",c);
                    render = null;
                    T.CombatLockEnd = false;
                    done(ts);
                };
                render = function(idx)
                {
                    try
                    {
                        if (idx == steps.len()) { finish(); return; }
                        if (idx == 0)
                        {
                            foreach (i,row in rows)
                            {
                                local px=x+1+2*(i%5), py=y+4-2*(i/5), generic=typeof row=="array";
                                local t=clone ::Const.World.Spawn.Troops[generic?row[0]:"BanditThug"];
                                if (!generic) t.Script <- "scripts/entity/tactical/enemies/"+row;
                                else if (row[2]!=null) t.Script <- M.Enemies.mountedScriptOf(row[1],row[2]);
                                t.Variant <- 0; t.Faction <- enemy;
                                local a=T.spawnUnit(t.Script,enemy,px,py,false);
                                if (!generic) a.attachFlightMountIfNeeded();
                                ::Tactical.Entities.setupEntity(a,t);
                                a.getSkills().onCombatStarted();
                                if (M.isMounted(a))
                                {
                                    if (S.Flight.Visuals.isFlyingMountState(a,M.getState(a)))
                                    {
                                        if (!S.Flight.isAirborne(a)) S.Flight.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                                        S.Flight.Visuals.refreshActor(a);
                                    }
                                    else V.refreshActor(a);
                                }
                                T.ensureVisible(a,::Tactical.getTileSquare(px,py));
                                actors.push(a);
                                c.eq(M.isMounted(a),i<10,"mounted row "+i);
                                foreach (group in [V.RiderBodyLayers,V.ShieldLayers,V.ArmsLayers,V.AllMountSpriteIDs,V.SocketLayers])
                                {
                                    foreach (id in group)
                                    {
                                        if (!a.hasSprite(id)) continue;
                                        local spr=a.getSprite(id);
                                        if (!spr.HasBrush || !spr.Visible) continue;
                                        local d=a.getSpriteOffset(id);
                                        local snap={ Actor=a, Key=id, Brush=spr.getBrush().Name, Scale=spr.Scale, X=d.X, Y=d.Y, Index=i, Person=(group!=V.AllMountSpriteIDs || id=="pale_mount_hand") };
                                        if (group==V.SocketLayers) fixed.push(snap);
                                        else layers.push(snap);
                                    }
                                }
                                T.logPair("subject",{slot=i,id=t.Script,mounted=i<10});
                            }
                            T.lightArena();
                            cam.zoomTo(1.03,2.0);
                        }
                        local k=steps[idx]/100.0, rise=rises[idx];
                        foreach (a in actors)
                        {
                            if (!M.isMounted(a) || !S.Flight.Visuals.isFlyingMountState(a,M.getState(a))) continue;
                            if (!S.Flight.isAirborne(a)) S.Flight.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                            S.Flight.Visuals.refreshActor(a);
                        }
                        // Scale from the saved foot line. Resampling from the previous step would accumulate drift.
                        foreach (s in layers)
                        {
                            // The near hand belongs to the character. Tack, barding, wounds and mount keep their anchor.
                            local foot=s.Index<10?-54.0:-46.0;
                            s.Actor.getSprite(s.Key).Scale=s.Scale*k;
                            s.Actor.setSpriteOffset(s.Key,::createVec(::Math.round(s.X*k)+rear(s,rise),::Math.round(foot+(s.Y-foot)*k)+lift(s,rise)));
                        }
                        cam.setPos(center.Pos);
                        ::Time.scheduleEvent(::TimeUnit.Real,1450,function(_)
                        {
                            try
                            {
                                foreach (s in fixed) c.ok(::Math.abs(s.Actor.getSprite(s.Key).Scale-s.Scale)<0.001,"fixed pedestal "+s.Index);
                                foreach (s in layers)
                                {
                                    local spr=s.Actor.getSprite(s.Key);
                                    c.ok(::Math.abs(spr.Scale-s.Scale*k)<0.001,"scale "+s.Index+" "+s.Key);
                                    local foot=s.Index<10?-54.0:-46.0;
                                    local off=s.Actor.getSpriteOffset(s.Key);
                                    c.ok(::Math.abs(off.X-::Math.round(s.X*k)-rear(s,rise))<1.0,"horizontal "+s.Index+" "+s.Key);
                                    c.ok(::Math.abs(off.Y-::Math.round(foot+(s.Y-foot)*k)-lift(s,rise))<1.0,"lift "+s.Index+" "+s.Key);
                                    c.ok(spr.HasBrush && spr.Visible && spr.getBrush().Name==s.Brush,"same pose "+s.Index+" "+s.Key);
                                }
                                cam.setPos(center.Pos);
                                local page=typeof rise=="string"?"seat_"+rise:"scale_"+steps[idx]+(rise>0?"_rider"+rise:"");
                                if (typeof rise=="string")
                                {
                                    foreach (i,a in actors)
                                    {
                                        local sample={Actor=a,Index=i,Person=true}, hat=a.hasSprite("helmet")?a.getSprite("helmet"):null;
                                        T.logPair("seat",{page=page,slot=i,lift=lift(sample,rise),mountLift=0,rearward=::Math.abs(rear(sample,rise)),helmet=hat!=null && hat.HasBrush?hat.getBrush().Name:"none"});
                                    }
                                }
                                T.logPair("screen_capture",{page=page});
                                ::Time.scheduleEvent(::TimeUnit.Real,2250,render,idx+1);
                            } catch(e) { c.ok(false,"check "+e); finish(); }
                        },null);
                    } catch(e) { c.ok(false,"render "+e); finish(); }
                };
                ::Time.scheduleEvent(::TimeUnit.Real,1200,render,0);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
