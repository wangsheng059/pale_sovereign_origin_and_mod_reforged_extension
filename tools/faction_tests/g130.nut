local mod = ::Hooks.register("z_tmp_cavalry_test_g130", "1.0.0", "Faction combat 130");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g130",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_130",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local E=M.Enemies,seed=::World.Assets.getSeedString(), h=F.hubs("north")[0];
                local slot=::Const.ItemSlot, types=::Const.Items.AmmoType;
                local newActor=function(spec)
                {
                    local a=T.spawnUnit(spec.Script,enemy,x+2,y+2,false);
                    if (spec.Script.find("noble_pegasus_scout")!=null) a.m.LockedLoadoutRoll=48;
                    if (spec.Script.find("goblin_sky_hunter")!=null) a.m.LoadoutRollOverride=48;
                    if (spec.Script.find("pale_crusader_witch_hunter")!=null && spec.Script.find("champion")==null) a.m.ForceCrossbowMode=true;
                    ::Tactical.Entities.setupEntity(a,spec);
                    a.getSkills().update();
                    return a;
                };
                T.caseRun(1300,"test_1300_ammunition",function(c)
                {
                    local paid=::Tactical.Entities.getAmmoSpent();
                    foreach (row in [
                        ["hunting_bow","quiver_of_arrows","quick_shot"],
                        ["war_bow","large_quiver_of_arrows","aimed_shot"],
                        ["war_bow","eagle_quiver_of_arrows","quick_shot"],
                        ["crossbow","quiver_of_bolts","reload_bolt"],
                        ["heavy_crossbow","large_quiver_of_bolts","reload_bolt"],
                        ["oriental/handgonne","powder_bag","reload_handgonne"],
                        ["oriental/handgonne","large_powder_bag","reload_handgonne"],
                        ["javelin","","throw_javelin"],
                        ["throwing_axe","","throw_axe"]
                    ])
                    {
                        local a=T.spawnUnit(dummy.Script,enemy,x+1,y+1,false);
                        local w=::new("scripts/items/weapons/"+row[0]), items=a.getItems();
                        local q=row[1]!=""?::new("scripts/items/ammo/"+row[1]):w;
                        if (row[2].find("reload_")==0) w.setLoaded(false);
                        items.equip(w);
                        if (q!=w) items.equip(q);
                        a.getSkills().update();
                        a.setActionPoints(9);
                        local skill=a.getSkills().getSkillByID("actives."+row[2]), starting=q.getAmmo(), max=q.getAmmoMax();
                        c.ok(!a.isPlayerControlled() && q.isEquipped() && starting>0 && starting<=max,row[0]+" equipped");
                        c.ok(skill!=null,"equipped skill "+row[2]);
                        if (skill!=null)
                        {
                            q.setAmmo(2);
                            local yes=skill.isUsable();
                            skill.consumeAmmo();
                            local first=q.getAmmo();
                            skill.consumeAmmo();
                            local last=q.getAmmo(), empty=skill.isUsable();
                            q.setAmmo(0);
                            local forced=skill.isUsable();
                            items.unequip(q);
                            items.equip(q);
                            T.logPair("ammo_use",{weapon=row[0],skill=row[2],initial=starting,capacity=max,ready=yes,first=first,last=last,after=empty,zero=forced,reequip=q.getAmmo()});
                            c.ok(yes && !forced,row[0]+" empty gate");
                            c.eq(starting,max,row[0]+" new stock");
                            c.eq(q.getAmmo(),0,row[0]+" no free refill");
                            if (q!=w)
                            {
                                q.setAmmo(1);
                                items.unequip(q);
                                items.equip(q);
                                c.eq(q.getAmmo(),1,row[0]+" partial pouch");
                                skill=a.getSkills().getSkillByID("actives."+row[2]);
                                if (row[2].find("reload_")==0)
                                {
                                    c.ok(skill.onUse(a,a.getTile()) && w.isLoaded(),"last charge loads "+row[2]);
                                    c.eq(q.getAmmo(),0,"last reload uses one unit");
                                    local shot=a.getSkills().getSkillByID(row[2]=="reload_bolt"?"actives.shoot_bolt":"actives.fire_handgonne");
                                    c.ok(shot!=null && shot.isUsable(),"last loaded shot remains usable");
                                }
                            }
                            c.ok(first==1 && last==0 && !empty,row[0]+" actual spend");
                        }
                        T.despawnUnit(a);
                    }
                    c.eq(::Tactical.Entities.getAmmoSpent(),paid,"enemy actions never charge the player");
                });
                T.caseRun(1301,"test_1301_ranged_loadouts",function(c)
                {
                    local specs=[
                        ["north","scout","pegasus",types.Bolts],
                        ["north","crossbow","",types.Bolts],
                        ["north","arbalest","",types.Bolts],
                        ["south","eagle","desert_eagle",types.Arrows],
                        ["south","eagle","golden_eagle",types.Arrows],
                        ["south","southern_golden_eagle_captain_boss","golden_eagle",types.Arrows],
                        ["south","gunner","",types.Powder],
                        ["court","goblin_marshal_boss","dire_mount_wolf",types.Bolts],
                        ["court","ambusher","",types.Arrows],
                        ["court","guerrilla","",types.Arrows],
                        ["court","bat_rider","cave_bat",types.Arrows],
                        ["court","hunter","sky_hunter_bat",types.Arrows],
                        ["holy","hunter","",types.Bolts],
                        ["holy","hunter_champ","",types.Bolts],
                        ["holy","witch_master","",types.Bolts]
                    ];
                    foreach (row in specs)
                    foreach (champ in [false,true])
                    {
                        local home=F.hubs(row[0])[0], u=F.unit(home,row[1],row[2],champ);
                        if (champ && (u.Boss || row[1]=="witch_master" || row[1]=="hunter_champ")) continue;
                        local t=F.troop(home,u,enemy), a=newActor(t), w=a.getMainhandItem(), q=a.getItems().getItemAtSlot(slot.Ammo);
                        local ok=q!=null && q.getAmmoType()==row[3] && q.getAmmo()>0 && q.getAmmo()<=q.getAmmoMax();
                        T.logPair("ammo_kit",{faction=a.getFaction(),initial=enemy,allied=a.isAlliedWithPlayer(),hostile=S.isHostileAmmoUser(a),unit=row[0]+"_"+row[1],mount=row[2]==""?"foot":row[2],champion=champ,weapon=w==null?"none":w.getID(),quiver=q==null?"none":q.getID(),n=q==null?0:q.getAmmo(),capacity=q==null?0:q.getAmmoMax(),ok=ok});
                        c.ok(w!=null && ok,row[0]+" "+row[1]+" "+champ);
                        c.ok(a.getFaction()==enemy && !("FH_EquipmentTeam" in t),"original allegiance restored");
                        if (q!=null)
                        {
                            local count=q.getAmmo();
                            c.eq(count,q.getAmmoMax(),"kit starts stocked "+row[1]);
                            q.consumeAmmo();
                            c.eq(q.getAmmo(),count-1,"real unit consumes ammo "+row[1]);
                        }
                        T.despawnUnit(a);
                    }
                    foreach (key in ["OrcSkyRaider","OrcWyvernRider"])
                    foreach (champ in [false,true])
                    {
                        local t=clone ::Const.World.Spawn.Troops[key];
                        t.Faction <- enemy;
                        t.Variant <- champ?1:0;
                        local a=newActor(t), bundles=0, left=0, max=0;
                        foreach (it in a.getItems().getAllItems())
                        {
                            if (it==null || ::MSU.isNull(it) || !it.isItemType(::Const.Items.ItemType.Weapon) || it.getAmmoMax()<=0) continue;
                            ++bundles; left+=it.getAmmo(); max+=it.getAmmoMax();
                        }
                        T.logPair("ammo_throw",{unit=key,champion=champ,stacks=bundles,n=left,capacity=max});
                        c.ok(bundles>0 && left>0 && left<=max,key+" stocked");
                        T.despawnUnit(a);
                    }
                });
                T.caseRun(1302,"test_1302_kill_reload",function(c)
                {
                    local h=F.hubs("holy")[0], paid=::Tactical.Entities.getAmmoSpent();
                    foreach (role in ["hunter_champ","witch_master"])
                    {
                        local a=newActor(F.troop(h,F.unit(h,role),enemy));
                        local w=a.getMainhandItem(), skills=a.getSkills();
                        local trait=skills.getSkillByID("trait.pale_crusader_heretic_bane");
                        local shot=skills.getSkillByID("actives.shoot_bolt"), q=a.getItems().getItemAtSlot(slot.Ammo);
                        c.ok(trait!=null && shot!=null && q!=null,"trait and crossbow "+role);
                        if (trait!=null && shot!=null && q!=null)
                        {
                            w.setLoaded(false);
                            local reload=::new("scripts/skills/actives/reload_bolt");
                            reload.setItem(w);
                            skills.add(reload);
                            q.setAmmo(0);
                            trait.onTargetKilled(null,shot);
                            c.ok(!w.isLoaded() && q.getAmmo()==0,"no free shot when empty");
                            q.setAmmo(2);
                            trait.onTargetKilled(null,shot);
                            T.logPair("kill_result",{type=role,last=trait.m.LastReloadRound,loaded=w.isLoaded(),remain=q.getAmmo()});
                            c.ok(w.isLoaded() && q.getAmmo()==1,"kill loads exactly one bolt "+role);
                            c.ok(!skills.hasSkill("actives.reload_bolt"),"no stale reload");
                            w.setLoaded(false);
                            trait.onTargetKilled(null,shot);
                            c.ok(!w.isLoaded() && q.getAmmo()==1,"once per round only");
                        }
                        T.despawnUnit(a);
                    }
                    c.eq(::Tactical.Entities.getAmmoSpent(),paid,"kill reload never charges the player");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
