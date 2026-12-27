local mod = ::Hooks.register("z_tmp_cavalry_test_g38", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g38",{
        Title="Faction world 38", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, eligible=S.isActive();
            T.caseRun(381,"test_381_illustrations",function(c)
            {
                local images=[];
                foreach (scene in ["FlightFlamewingBoss","FlightMountainGryphons","FlightNightSwarms","FlightSwampWyverns"])
                {
                    local intro=S.battleLoadingData(true,scene);
                    c.eq(intro.imagePath.find("pale_flight_battle_pale_")!=null,eligible,"origin "+scene);
                    images.push(intro.imagePath);
                }
                local got=false;
                for (local i=0;i<8 && !got;++i)
                {
                    local d=S.battleLoadingData(true,"CrusaderHQ");
                    if (d.imagePath.find("pale_flight_battle_")!=null)
                    {
                        got=true;
                        c.eq(d.imagePath.find("pale_flight_battle_pale_")!=null,eligible,"gryphon");
                    }
                }
                c.ok(got,"HQ");
                local e=::new("scripts/events/events/pale_evt_camel_startles_horse_event");
                foreach (key in ["evt_mount_camel_horse","evt_mount_grooming_bones","evt_mount_hellhound_howl","evt_mount_serpent_shed","evt_mount_spider_silk","evt_mount_stubborn_boar","evt_flight_eagle_eyrie","evt_flight_night_scavengers","evt_flight_raptor_vulture","evt_flight_sand_vulture","evt_flight_wounded_pegasus","evt_flight_wyvern_molt"])
                {
                    e.m.Banner=key+".jpg";
                    c.eq(e.encounterBanner(),(eligible?"fh_pale_":"")+key+".jpg","shared "+key);
                }
                e.m.Banner="evt_flight_bone_watch.jpg";
                c.eq(e.encounterBanner(),e.m.Banner,"exclusive");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
