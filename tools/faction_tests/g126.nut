local mod = ::Hooks.register("z_tmp_cavalry_test_g126", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g126",{
        Title="Faction world 126", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local G=S.EventGrowth,Trait=M.Traits,w=::World.Assets, chief=S.chief(), start=G.day(), day=start, origDay=G.day,origRoll=G.roll;
            S.set("IntroPending",0); world.setPause(true);
            G.roll=function(n){return true;};
            G.day=function(){return day;};
            local riders=[chief];
            foreach(b in ::World.getPlayerRoster().getAll()) if(b.getID()!=chief.getID()) riders.push(b);
            local archer=S.createUndead("archer",null,false);
            local av=archer.getSkills();
            local dread=::new(S.uevtTraitScript("vertigo"));
            if (!av.hasSkill(dread.getID())) av.add(dread);
            T.equipLoadout(archer,"scripts/items/weapons/crossbow","scripts/items/ammo/quiver_of_bolts",null,null);
            local gryphon=M.newRecord("royal_gryphon",{Traits="gryphon_heavy_frame"});
            local spare=M.newArmorRecord("gryphon_plate_barding",{Val=10});
            local saddle=M.makeArmorItem(spare);
            w.getStash().add(saddle);
            local hyena=M.newRecord("tamed_hyena",{Traits="hyena_bully"}), bird=M.newRecord("desert_eagle",{Traits="raptor_ground_shy"});
            local horse=M.newRecord("warhorse",{Traits="horse_spear_shy"});
            M.updateBoundRecord(chief,gryphon);
            M.updateBoundRecord(riders[1],hyena);
            M.updateBoundRecord(archer,bird);
            M.updateBoundRecord(riders[2],horse);
            local function setup()
            {
                w.setMoney(7500);
                w.addAmmo(50); w.addArmorParts(50);
                S.set("Reserve",30);
                w.getStash().add(::new("scripts/items/supplies/bread_item"));
                w.updateFood();
            }
            local specs=[["gryphon_nest_pride",32],["hyena_bone_pit",28],["high_wind_trial",30],["cavalry_tilt_drill",32],["ashen_shrine_test",35]];
            foreach(i,spec in specs) T.caseRun(1261+i,"test_"+(1261+i)+"_story",function(c){
                local id="event.pale_evt_"+spec[0], e=::World.Events.getEvent(id);
                c.ok(e!=null,"registered "+id);
                if(e==null)return;
                c.eq(e.m.Cooldown/::World.getTime().SecondsPerDay,spec[1],"days");
                if(i==1)
                {
                    ::World.Flags.set("Pale.RiderVictoryHour",S.worldHours()-37);
                    e.onUpdateScore(); c.eq(e.m.Score,0,"37h");
                    ::World.Flags.set("Pale.RiderVictoryHour",S.worldHours()-36);
                }
                if(i==2) e.playerTileType=@() ::Const.World.TerrainType.Hills;
                if(i==4)
                {
                    e.onUpdateScore();c.eq(e.m.Score,0,"before victory");
                    S.set("CrusaderWins",1);
                    if(!av.hasSkill("trait.pale_zombie_holy_dread")) av.add(::new(S.uevtTraitScript("zombie_holy_dread")));
                }
                for(local k=0;k<3;++k)
                {
                    setup(); e.clear(); e.onUpdateScore();
                    c.ok(e.m.Score>0 && e.m.Score<10,"positive "+id);
                    e.onPrepare();
                    local vars=[];e.onPrepareVariables(vars);
                    local intro=e.m.Screens[0], result=e.m.Screens[1];
                    intro.start(e);
                    c.ok(intro.Text.len()>80 && intro.Text.find(".jpg")!=null,"intro");
                    c.eq(intro.Options.len(),3,"options "+id+" "+k);
                    if (intro.Options.len()<=k) continue;
                    local coins=w.getMoney(), ammo=w.getAmmo(),tools=w.getArmorParts(),food=w.getFood();
                    c.eq(intro.Options[k].getResult(e),"B","resolve");
                    result.start(e);
                    c.ok(result.Text.len()>75 && e.m.Message.len()>24,"story");
                    if (i==0 && k==0)
                    {
                        c.eq(coins-w.getMoney(),80,"gold");
                        c.eq(tools-w.getArmorParts(),8,"tools");
                        c.eq(saddle.getRecord().Val,M.Armors[spare.Armor].Armor,"repaired");
                        c.ok(!Trait.hasTrait(M.getBoundRecord(chief),"gryphon_heavy_frame"),"burden");
                    }
                    if (i==1 && k==0)
                    {
                        c.eq(food-w.getFood(),5,"bones");
                        c.ok(!Trait.hasTrait(M.getBoundRecord(riders[1]),"hyena_bully"),"bully");
                    }
                    if (i==2 && k==0) c.ok(!av.hasSkill("trait.pale_vertigo"),"cured fear");
                    if (i==2 && k==1) c.eq(ammo-w.getAmmo(),10,"archery");
                    if (i==3 && k==0) c.ok(!Trait.hasTrait(M.getBoundRecord(riders[2]),"horse_spear_shy"),"stakes");
                    if (i==4 && k==0) c.ok(!av.hasSkill("trait.pale_zombie_holy_dread"),"shrine");
                    T.logPair("training",{event=spec[0],choice=k+1,score=e.m.Score,lines=e.m.Effects.len()});
                    e.clear();
                }
            });
            T.caseRun(1266,"test_1266_event_caps",function(c){
                local e=::World.Events.getEvent("event.pale_evt_gryphon_nest_pride");
                local r=M.newRecord("warhorse",{Traits="horse_spear_shy,acq_veteran",Trained=true});
                local item=M.makeMountItem(r);
                w.getStash().add(item);
                local entry={Record=item.getRecord(),Item=item,Rider=null};
                c.approx(e.mountTraitWeight([entry],["horse_spear_shy"],7),9.1,0.01,"negative");
                c.ok(e.removeMountTrait(entry,["horse_spear_shy"]),"clear trained");
                c.ok(item.getRecord().Trained,"retains paid mark");
                c.ok(e.giveMountTrait(entry,["horse_draft_blood"],35),"learn");
                c.eq(item.getRecord().LastTraitDay,day,"date");
                day+=14;
                c.ok(!e.giveMountTrait(entry,["living_nimble"],40),"14 days blocked");
                day++;
                c.ok(e.giveMountTrait(entry,["living_nimble"],40),"day15");
                c.eq(e.regularMountTraits(entry),2,"veteran exempt");
                c.approx(e.mountTraitWeight([entry],[],6),3.0,0.01,"full");
                day+=15;
                c.ok(!e.giveMountTrait(entry,["horse_steady_ranks"],40),"third blocked");
                c.ok(e.removeMountTrait(entry,["living_nimble"])==false,"positive protected");
                c.ok(!e.giveMountTrait(entry,["wyvern_old_scales"],35),"wrong species");
                local copy=M.unpack(M.pack(item.getRecord()));
                c.ok(copy.Traits==item.getRecord().Traits && copy.LastTraitDay==day-15,"persist");
            });
            G.day=origDay;G.roll=origRoll;
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
