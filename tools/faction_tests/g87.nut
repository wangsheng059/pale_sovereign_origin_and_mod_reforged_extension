local mod = ::Hooks.register("z_tmp_cavalry_test_g87", "1.0.0", "Faction combat 87");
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
    T.registerGroup(mod,"g87",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_87",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local c=T.newChecker(), units=[], cam=::Tactical.getCamera();
                local center=::Tactical.getTileSquare(x+5,y+2), slots=[
                    ["knight_warhorse","knight_barding"],["dire_mount_wolf","leather_beast_armor"],["tamed_hyena","spiked_beast_armor"],
                    ["war_boar","crude_boar_armor"],["war_camel","scale_camel_barding"],["necroserpent","bone_scale_serpent_armor"],
                    ["venomfang_spider","spider_carapace"],["giant_spider","giant_spider_chitin_armor"],["undead_giant_spider","giant_spider_chitin_armor"],
                    ["royal_gryphon","gryphon_plate_barding"],["royal_pegasus","mail_barding"],["golden_eagle","raptor_scale_barding"],
                    ["sky_hunter_bat","bat_leather_harness"],["wyvern_tamed","crude_wyvern_barding"],["ash_vulture","feathered_caparison"]];
                local function rider(tile,key,armor,goblin,air,broken)
                {
                    local a=T.spawnUnit("scripts/entity/tactical/player",pc,tile.SquareCoords.X,tile.SquareCoords.Y,false);
                    if (goblin) F.fitGoblin(a,"goblin_beast_scout");
                    else a.setStartValuesEx(["militia_background"],false);
                    c.ok(a.getSprite("head").HasBrush && a.getSprite("head").Visible,"live head "+key);
                    F.giveSkill(a,"perks/perk_pale_mounted_combat");
                    F.give(a,goblin?"weapons/greenskins/goblin_notched_blade":"weapons/arming_sword",false,false);
                    F.give(a,goblin?"shields/buckler_shield":"shields/kite_shield",false,false);
                    F.give(a,goblin?"armor/fh_scout_coat":"armor/leather_lamellar",false,false);
                    if (!goblin && air) F.give(a,"helmets/nasal_helmet",false,false);
                    local r=M.newRecord(key,{Variant=0,Source="test",Champ=false,FactoryGiven=true});
                    c.ok(armor!="" && M.checkArmor(key,armor)==null,"valid armor "+key+"/"+armor);
                    if (armor!="" && M.checkArmor(key,armor)==null)
                    {
                        M.putArmor(r,M.newArmorRecord(armor,{Source="test"}));
                        if (broken) r.ArmorVal=::Math.max(1,r.ArmorVal/4);
                    }
                    local st=M.attach(a,r);
                    if (broken) r.Dur=r.DurMax/3;
                    c.ok(st!=null && st.Riding && M.isMounted(a),"attached "+key);
                    a.getSkills().update();
                    if (air && S.Flight.isFlyingMount(key)) c.ok(S.Flight.enterAirborne(a,{Instant=true}),"air "+key);
                    if (S.Flight.isFlyingMount(key)) S.Flight.Visuals.refreshActor(a);
                    else M.Visuals.refreshActor(a);
                    if (goblin)
                    {
                        c.ok(a.getSprite("body").isFlippedHorizontally(),"green body "+key);
                        c.ok(!a.getSprite("head").isFlippedHorizontally() && !a.getSprite("armor").isFlippedHorizontally(),"recruit face and coat "+key);
                    }
                    T.ensureVisible(a,tile);
                    units.push(a);
                    return a;
                }
                local pages=["ground","air","injured","ring"],render=null;
                render=function(idx)
                {
                    try
                    {
                        foreach (a in units) { M.detach(a);T.despawnUnit(a); }
                        units.clear();
                        if (idx>=pages.len())
                        {
                            T.finishCase(870,"test_870_mount_gallery",c);
                            render=null;
                            T.CombatLockEnd=false;
                            done(ts);
                            return;
                        }
                        if (idx==3)
                        {
                            rider(center,"giant_spider","giant_spider_chitin_armor",true,false,false);
                            foreach (i,k in [9,10,6,12,0,11])
                            {
                                local row=slots[k];
                                rider(center.getNextTile(i),row[0],row[1],true,false,false);
                            }
                        }
                        else
                        {
                            foreach (i,row in slots)
                            {
                                local px=x+1+2*(i%5),py=y+2*(i/5);
                                rider(::Tactical.getTileSquare(px,py),row[0],row[1],idx==0 || i==7 || i==8 || i==12,idx==1,idx==2);
                            }
                        }
                        T.lightArena();
                        cam.zoomTo(idx==3?1.0:1.1,2.0);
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
                        T.finishCase(870,"test_870_mount_gallery",c);
                        T.CombatLockEnd=false;
                        done(ts);
                    }
                };
                ::Time.scheduleEvent(::TimeUnit.Real,1200,render,0);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
