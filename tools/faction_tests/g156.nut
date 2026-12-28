local mod = ::Hooks.register("z_tmp_cavalry_test_g156", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g156",{
        Title="Faction world 156", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_156",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local types=["WildWyvernYoung","WildWyvern","WildGryphon","WildEagle","FrostEagle","BPAshVulture","WildGiantSpider","PaleBarrowCrows","VampiricBat","RFDraugrFrostRaven"];
                local names=["wild_wyvern_young","wild_wyvern","wild_gryphon","wild_eagle","frost_eagle","bp_ash_vulture","wild_giant_spider","pale_barrow_crows","vampiric_bat","rf_draugr_frost_raven"];
                local cages=[], actors=[], pets=::Const.Faction.PlayerAnimals, fl=S.Flight;
                local center=::Tactical.getTileSquare(ar.X+7,ar.Y+4);
                local inspect=function(a,id,c)
                {
                    local layers="";
                    foreach(k in ["body","head","injury","body_blood","arms_icon","shield_icon"])
                        if(a.hasSprite(k))
                        {
                            local s=a.getSprite(k);
                            if (s.HasBrush && (k=="body" || k=="injury" || k=="body_blood") && id.find("giant_spider")==null)
                                c.ok(s.isFlippedHorizontally(),id+" "+k);
                            if(s.HasBrush) layers+=k+"_"+s.getBrush().Name+"_"+(s.isFlippedHorizontally()?1:0)+",";
                        }
                    T.logPair("face",{unit=id,layers=layers});
                };
                T.caseRun(1560,"test_1560_pets",function(c)
                {
                    foreach(i,k in names)
                    {
                        foreach(dead in [false,true])
                        {
                            if(dead && i>=7) continue;
                            local id=(dead?"bgp_":"")+"pale_"+k;
                            local it=::new("scripts/items/accessory/wardog_item");
                            it.setType(::Const.Companions.TypeList[dead?"BGP_"+k:types[i]]);
                            cages.push(it);
                            local a=T.spawnUnit("scripts/companions/types/companions_"+id,pets,ar.X+2+(i%5)*2,ar.Y+1+(i/5)*4+(dead?2:0),false);
                            c.ok(a!=null,id);
                            actors.push(a);
                            a.setItem(it);
                            a.setVariant(1);
                            a.applyCompanionScaling();
                            inspect(a,id,c);
                        }
                    }
                });
                local shot=function(page)
                {
                    T.lightArena();
                    ::Tactical.getCamera().setPos(center.Pos);
                    ::Time.scheduleEvent(::TimeUnit.Real,1100,function(p){T.logPair("screen_capture",{page=p});},page);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,2400,function(_){shot("released");},null);
                ::Time.scheduleEvent(::TimeUnit.Real,6200,function(_)
                {
                    T.caseRun(1561,"test_1561_landed",function(c)
                    {
                        foreach(i,a in actors)
                        {
                            if(fl.isAirborne(a)) fl.landActor(a,"active");
                            a.setVariant(2);
                            a.setHitpoints(::Math.max(1,a.getHitpointsMax()/3));
                            a.setDirty(true);
                            inspect(a,names[i<14?i/2:i-7],c);
                            c.ok(!fl.isAirborne(a),"on ground");
                        }
                    });
                    shot("wounded");
                    ::Time.scheduleEvent(::TimeUnit.Real,3900,function(end){T.CombatLockEnd=false;done(ts);},null);
                },null);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
