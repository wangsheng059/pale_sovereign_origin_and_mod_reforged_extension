local mod=::Hooks.register("z_tmp_cavalry_test_g131","1.0.0","Optional soundtrack routing");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, D=S.Difficulty;
    T.registerGroup(mod,"g131",{
        Title="Optional soundtrack routing", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            T.caseRun(1310,"test_1310_optional_music",function(c)
            {
                local enabled=::Hooks.hasMod("mod_pale_soundtrack"), music=::Const.Music;
                T.logPair("soundtrack",{enabled=enabled});
                c.ok(("applyVanillaReforgedMusic" in S)==enabled,"optional music module");
                foreach (name in ["CultistBossTracks","PaleCrusaderTracks","PaleCrusaderBossTracks","FactionBossTracks","TownRaidTracks"])
                    c.ok((name in music)==enabled,"optional pool "+name);
                c.ok(music.CultistTracks.len()>0 && music.NobleTracks.len()>0,"fallback music");
                local emit=function(name,arr)
                {
                    local seen={};
                    foreach (path in arr)
                    {
                        if (typeof path!="string" || path.find("music/")!=0) continue;
                        if (path in seen) continue;
                        seen[path] <- true;
                        T.logPair("track",{pool=name,file=path});
                    }
                };
                foreach (name,val in music)
                {
                    if (typeof val=="array") emit(name,val);
                    else if (name=="FactionBossTracks") foreach (tag,pool in val) emit(tag,pool);
                }
                if (enabled)
                {
                    c.eq(music.MenuTracks.len(),2,"menu");
                    c.eq(music.PaleCrusaderTracks.len(),2,"crusader battle");
                    c.eq(music.CultistTracks.len(),2,"cultist battle");
                    foreach (key in ["NobleCitadel","SouthernCity","GoblinCourt","OrcStronghold","UndeadCitadel","BlackPyramid","SunkenLibrary",
                                    "BarbarianStronghold","NecropolisDefense","Kraken","Ijirok","WitchHut","Lindwurm"])
                        c.ok(key in music.FactionBossTracks && music.FactionBossTracks[key].len()==1,"boss route "+key);
                    c.ok(music.RF_DraugrTracks.find("music/rf_draugr_new_01.ogg")!=null,"draugr");
                    foreach (tag, expected in {
                        OrientalCityState=music.OrientalCityStateTracks, OrientalBandits=music.OrientalBanditTracks,
                        Arena=music.ArenaTracks, Cultists=music.CultistTracks,
                        RF_Draugr=music.RF_DraugrTracks, PaleCrusaders=music.PaleCrusaderTracks,
                        StrongholdEnemies=music.BeastsTracks
                    })
                    {
                        local idx=::Const.Faction[tag];
                        c.ok(idx<music.BattleTracks.len() && music.BattleTracks[idx]==expected, "combat fallback "+tag);
                    }
                    foreach (i,tracks in music.BattleTracks) emit("battle_"+i,tracks);
                    c.ok(music.OrientalCityStateTracks.find("music/oriental_battle_new_01.ogg")!=null,"city-state");
                }
                else c.ok(music.CultistTracks.find("music/band_of_drums.ogg")!=null,"base cultist fallback");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
