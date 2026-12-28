local mod=::Hooks.register("z_tmp_cavalry_test_g132","1.0.0","Score selection in live game scenes");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, D=S.Difficulty;
    local played=[], soundtrack=::Const.Music, native=::Music.setTrackList;
    // Observe and forward the game's real requests in this isolated test process.
    ::Music.setTrackList=function(list,fade,keep=null)
    {
        local name="other";
        foreach (k,arr in soundtrack)
        {
            if (typeof arr=="array" && list==arr) name=k;
        }
        foreach (k,arr in soundtrack.FactionBossTracks) if (arr==list) name=k;
        local track=list!=null && list.len()>0?list[0]:"empty";
        played.push({name=name,list=list});
        ::logInfo("[MUSICQA] event="+name+" first="+track+" date="+::Time.getRealTimeF());
        if (keep==null) return native.call(::Music,list,fade);
        return native.call(::Music,list,fade,keep);
    };
    local credits=0,leave=0.0;
    mod.hook("scripts/states/main_menu_state",function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (T.BootSent || this.m.MainMenuScreen==null || !this.m.MainMenuScreen.isVisible() ||
                this.m.MainMenuScreen.isAnimating() || this.isInLoadingScreen()) return;
            if (credits==0)
            {
                ++credits;
                T.BootReadyAt=::Time.getRealTimeF()+6.5;
                this.main_menu_module_onCreditsPressed();
                leave=::Time.getRealTimeF()+3.1;
            }
            else if (credits==1 && ::Time.getRealTimeF()>=leave)
            {
                ++credits;
                this.credits_module_onDone();
            }
        };
    });
    T.registerGroup(mod,"g132",{
        Title="Live soundtrack and battle selection",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local music=::Const.Music, bosses=music.FactionBossTracks;
            local events=function(tag)
            {
                foreach (r in played) if (r.name==tag) return true;
                return false;
            };
            T.caseRun(1320,"test_1320_live_menu_and_world",function(c)
            {
                c.ok(events("MenuTracks"),"main menu played");
                c.ok(events("CreditsTracks") && credits==2,"credits opened and closed");
                c.ok(events("PaleSovereignIntroTracks"),"pale intro");
                local player=world.getPlayer(), origin=player.getPos(), fm=::World.FactionManager, crisis=fm.getGreaterEvil(), old=crisis.Phase;
                local size=::World.getMapSize(), south=F.site(F.hubs("south")[0]), north=F.site(F.hubs("north")[0]);
                foreach (flag in [false,true])
                {
                    crisis.Phase=flag?::Const.World.GreaterEvilPhase.Live:0;
                    foreach (s in [false,true])
                    {
                        local tile=(s?south:north).getTile();
                        if ((tile.SquareCoords.Y < size.Y*0.2)!=s) tile=::World.getTileSquare(20,s?9:size.Y-30);
                        player.setPos(tile.Pos);
                        world.setWorldmapMusic(false);
                        local key="WorldmapTracks"+(flag?"GreaterEvil":"")+(s?"South":"");
                        c.eq(played.top().name,key,"map track "+key);
                    }
                }
                crisis.Phase=old;
                player.setPos(origin);
                local get=::World.getTime;
                ::World.getTime=function(){return {IsDaytime=true};};
                local towns={};
                foreach (town in ::World.EntityManager.getSettlements())
                {
                    local a=town.getMusic();
                    foreach (key in ["CityStateTracks","StrongholdTracks","VillageTracks","CityTracks"])
                        if (a==music[key]) towns[key] <- true;
                }
                ::World.getTime=get;
                foreach (key in ["CityStateTracks","StrongholdTracks","VillageTracks","CityTracks"]) c.ok(key in towns,"real town "+key);
                local castleTile=F.findPlot(north,{Terrain=["Plains"]});
                local castle=::World.spawnLocation("scripts/entity/world/settlements/stronghold_player_base",castleTile.Coords);
                c.ok(castle.getMusic()==music.NecropolisInteriorTracks,"player castle via getMusic");
                local seen=0;
                foreach (f in fm.getFactions())
                {
                    if (f==null || ::MSU.isNull(f)) continue;
                    local pool=f.getCombatMusic();
                    foreach (key in ["NobleTracks","CivilianTracks","BeastsTracks","BeastsTracksSouth","UndeadTracks","BarbarianTracks","BanditTracks",
                                     "OrientalBanditTracks","GoblinsTracks","OrcsTracks","OrientalCityStateTracks","RF_DraugrTracks","PaleCrusaderTracks","CultistTracks"])
                        if (pool==music[key]) {T.logPair("scene_faction",{type=f.getType(),pool=key});++seen;break;}
                }
                c.ok(seen>=8,"real faction assignments");
                world.setWorldmapMusic(false);
            });
            T.caseRun(1321,"test_1321_battle_routes",function(c)
            {
                local scene=function(tag,properties,expected)
                {
                    local track=S.resolveSoundtrackCombat(properties);
                    local matched=track==expected;
                    T.logPair("battle_music",{scene=tag,pass=matched,first=track==null||!track.len()?"default":track[0]});
                    c.ok(matched,tag);
                };
                foreach (pair in [["court",bosses.GoblinCourt],["holy",music.PaleCrusaderBossTracks],["south",bosses.SouthernCity],["north",bosses.NobleCitadel]])
                    scene(pair[0],{Parties=[F.site(F.hubs(pair[0])[0])]},pair[1]);
                foreach (row in [["Stronghold",bosses.NecropolisDefense],["SunkenLibrary",bosses.SunkenLibrary],["GoblinCity",bosses.GoblinCourt],
                                 ["Kraken",bosses.Kraken],["Lindwurms",bosses.Lindwurm],["Hexen",bosses.WitchHut]])
                    scene(row[0],{CombatID=row[0]},row[1]);
                foreach (row in [["sunken_library",bosses.SunkenLibrary],["black_monolith",bosses.UndeadCitadel],["black_pyramid",bosses.BlackPyramid],["pale_crusader_hq",music.PaleCrusaderBossTracks]])
                    scene("map_"+row[0],{LocationTemplate={Template=["tactical."+row[0]]},PaleInquisitionFight=true},row[1]);
                foreach (row in [["lindwurm",bosses.Lindwurm],["trickster_god",bosses.Ijirok],["kraken",bosses.Kraken],["hexe",bosses.WitchHut]])
                    scene(row[0],{Entities=[{Template={},Script="scripts/entity/tactical/enemies/"+row[0]}]},row[1]);
                scene("inquisition",{PaleInquisitionFight=true},music.PaleInquisitionTracks);
                foreach (pair in [["south",bosses.SouthernCity],["north",bosses.NobleCitadel],["town",music.TownRaidTracks]])
                    scene("assault_"+pair[0],{CombatID="ConquestAssault",Music=pair[1],Parties=[F.site(F.getHub("court"))]},pair[1]);
                scene("siege_defence",{CombatID="ConquestSiege",Music=bosses.NecropolisDefense},bosses.NecropolisDefense);
                local party=::World.spawnEntity("scripts/entity/world/party",world.getPlayer().getTile().Coords);
                party.setFaction(::World.FactionManager.getFactionOfType(::Const.FactionType.Orcs).getID());
                party.m.Resources <- 1000;
                scene("roaming",{Parties=[party]},null);
                party.getFlags().set("PaleInquisitionSquad",true);
                scene("chasing",{Parties=[party]},music.PaleInquisitionTracks);
                party.die();
                local sites={["location.tundra_elk_location"]=bosses.Ijirok};
                sites["location.sunken_library"] <- bosses.SunkenLibrary;
                sites["location.black_pyramid"] <- bosses.BlackPyramid;
                sites["location.witch_hut"] <- bosses.WitchHut;
                sites["location.kraken_cult"] <- bosses.Kraken;
                sites["location.cultist_legendary_camp"] <- music.CultistBossTracks;
                sites["location.pale_crusader_hq"] <- music.PaleCrusaderBossTracks;
                foreach (loc in ::World.EntityManager.getLocations())
                    if (loc!=null && !::MSU.isNull(loc) && loc.getTypeID() in sites)
                        scene("real_"+loc.getTypeID(),{Parties=[loc]},sites[loc.getTypeID()]);
                foreach (row in [["Retirement1Tracks","bleak"],["Retirement2Tracks","bleak"],["Retirement3Tracks","triumph"],["Retirement4Tracks","triumph"]])
                    c.ok(music[row[0]].find("music/retirement_"+row[1]+"_new.ogg")!=null,row[0]);
            });
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"Lindwurms",[dummy],function(ts)
            {
                T.caseRun(1322,"test_1322_scripted_battle",function(c)
                {
                    c.ok(ts.m.StrategicProperties.Music==bosses.Lindwurm,"strategic score reaches battle");
                    c.ok(events("Lindwurm"),"real tactical track request");
                });
                ::Time.scheduleEvent(::TimeUnit.Real,2600,function(_){T.CombatLockEnd=false;done(ts);},null);
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
