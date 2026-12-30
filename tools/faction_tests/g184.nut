// Real corpses, release scripts and post-scaling behaviors. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g184", "1.0.0", "Coffin and AI lifecycle");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    local species=[
        "wild_tundra_mammoth","barbarian_tundra_mammoth","wild_rock_unhold","orc_rock_unhold","orc_bog_unhold",
        "orc_scar_snatcher","orc_bone_flayer","orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter",
        "wild_giant_spider","orc_shaman","goblin_sky_hunter","goblin_bat_rider","orc_sky_raider","orc_wyvern_rider",
        "wild_gryphon","wild_eagle","frost_eagle","wild_wyvern","wild_wyvern_young","bp_ash_vulture",
        "vampiric_bat","rf_draugr_frost_raven","pale_barrow_crows"
    ];

    local kits=["orc_scar_snatcher","orc_bone_flayer","orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter"];
    local natural=species.len();
    species.extend(kits);
    species.extend(kits);
    local function facing(c,a,key,mode)
    {
        local ally=a.isAlliedWithPlayer(), row={key=key,ally=ally}, flags=a.getFlags();
        local kit=flags.get("FH_ScarKit"), where=mode+" "+key;
        if (kit=="dual" || kit=="dual_axe")
        {
            local expected=kit=="dual"?"orc_cleaver":"orc_axe";
            local main=F.slotItem(a.getItems(),::Const.ItemSlot.Mainhand),off=F.slotItem(a.getItems(),::Const.ItemSlot.Offhand);
            row.kit <- kit;
            row.main <- main==null?"none":main.ClassName;
            row.off <- off==null?"none":off.ClassName;
            c.ok(main!=null && off!=null && main!=off && row.main==expected && row.off==expected,where+" "+kit+" "+row.main+"/"+row.off);
            foreach (slot in ["arms_icon","shield_icon"])
                c.ok(a.hasSprite(slot) && a.getSprite(slot).HasBrush && a.getSprite(slot).Visible,where+" visible "+slot);
        }
        local left=key.find("orc_")==0 && !(key in F.AnimalSkins) || key.find("goblin_")==0 || a.getFlags().has("pale_wild_flyer");
        foreach(id in ["body","head","injury","injury_body","body_blood","body_blood_always","armor","helmet","arms_icon","shield_icon","mount_back","mount_front"])
        {
            if (!a.hasSprite(id)) continue;
            local sprite=a.getSprite(id);
            if (!sprite.HasBrush) continue;
            local name=sprite.getBrush().Name;
            row[id] <- name+(sprite.isFlippedHorizontally()?"_flip":"_plain");
            local hand=id=="arms_icon" || id=="shield_icon" || id=="mount_back" || id=="mount_front";
            if (hand || id=="body" || id=="head" || id=="injury" || id=="injury_body" || id=="body_blood" || name.find("fh_unit_")==0 && sprite.Visible)
                c.eq(sprite.isFlippedHorizontally(),(hand || !left)?!ally:ally,where+" "+id+" "+name);
        }
        T.logPair("facing_"+mode,row);
    }
    local function survey(c, a, key, mode, foe)
    {
        facing(c,a,key,mode);
        local ag=a.getAIAgent(), sk=a.getSkills(), label=key+" "+mode;
        c.ok(!a.getFlags().has("FH_TrainingGrade"),"no inherited enemy training "+label);
        c.ok(ag!=null && !::MSU.isNull(ag),"agent "+label);
        sk.update();
        a.setActionPoints(a.getActionPointsMax());
        a.setFatigue(0);
        T.ensureVisible(a,foe.getTile());
        ag.onTurnStarted();
        local opponents=ag.getKnownOpponents();
        opponents.clear();
        opponents.push({Actor=::MSU.asWeakTableRef(foe), Tile=foe.getTile(), TTL=6});
        local front=ag.getBehavior(ids.FH_Special), ride=ag.getBehavior(ids.PaleMountedCharge);
        c.ok(ride!=null,"heuristic "+label);
        if (key in F.FrontierSpecies || key=="wild_giant_spider")
            c.ok(front!=null,"species behavior "+label);
        if (mode=="raised") c.ok(S.isRaisedFighter(a),"raised role "+label);
        local plan=front==null?null:F.commandPlan(a,opponents);
        if (front!=null && plan!=null)
        {
            c.ok(front.onEvaluate(a)>0 && front.m.Plan!=null,"agent accepts "+label);
            c.ok(front.m.Plan.Skill.getID()==plan.Skill.getID(),"consistent skill "+label);
        }
        local pick=AI.evaluateActor(ride,a,{});
        local native="", extra="", actions="", count=0, other="";
        foreach (s in sk.m.Skills)
        {
            if (s==null || s.isGarbage()) continue;
            if (s.isType(types.Racial)) native+=s.getID()+",";
            else if (s.isType(types.Perk)) extra+=s.getID()+",";
            else if (s.isActive())
            {
                actions+=s.getID()+",";
                if (s.isAttack()) ++count;
                if (s.getID().find("actives.")==0 && s.getID().slice(8) in F.Actions && s.m.IsWeaponSkill && s.getItem()!=null)
                    c.ok(s.getItem() instanceof ::WeakTableRef && !s.getItem().isNull(),"weak weapon reference "+s.getID());
            }
            else if (s.getID().find("terrain.")!=0 && s.getID().find("special.")!=0) other+=s.getID()+",";
        }
        c.ok(count>0,"retains attacks "+label);
        if (mode=="pet")
        {
            c.eq(extra,"perk.pathfinder,","learned perk only "+label);
            c.ok(sk.hasSkill("effects.bgp_bound_restraint"),"bound restraint "+label);
            c.ok(native.len()>0,"species passive "+label);
            if (key in F.FrontierSpecies)
            {
                local race=F.FrontierSpecies[key][11];
                c.ok(sk.hasSkill("racial."+race),"correct race "+key);
                local actions=race=="orc_scarhide"?"orc_scar_pounce":F.Racials[race][3];
                foreach (id in ::split(actions," ")) c.ok(sk.hasSkill("actives."+id),"native active "+id);
                if (race=="rock_unhold" || race=="tundra_mammoth")
                    foreach (id in ["sweep","fling_back","unstoppable_charge"])
                        c.ok(!sk.hasSkill("actives."+id),"no inherited giant action "+key+"/"+id);
                if (race=="bog_unhold") c.ok(sk.hasSkill("actives.sweep"),"bog unhold retains normal sweep");
            }
            if (key=="orc_shaman")
                foreach (id in ["ere_we_go","skull_crack","totem_gaze"])
                    c.ok(sk.hasSkill("actives.orc_shaman_"+id),"native shaman "+id);
            if (key=="wild_giant_spider") c.ok(sk.hasSkill("actives.pale_giant_spider_bite") && sk.hasSkill("actives.pale_giant_spider_web"),"native spider");
            if (S.Flight.isSoloFlyer(a)) c.ok(sk.hasSkill("actives.pale_fly_over") && sk.hasSkill("actives.pale_land"),"keeps flight "+key);
        }
        T.logPair(mode+"_"+key,{ role=ag.ClassName, baseAI=pick==null?"none":pick.Mode,
            frontAI=plan==null?"none":plan.Skill.getID(), species=native+"-", perks=extra+"-", active=actions+"-", other=other+"-" });
    }

    T.registerGroup(mod,"g184",{
        Title="Raising and unleashing", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=12, ArenaH=9, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            T.caseRun(1841,"late_damage_and_sacrifice",function(c)
            {
                local spawn=function(x) {return T.spawnUnit(root+"enemies/bandit_thug",enemy,ar.X+x,ar.Y+1);};
                local a=spawn(2), b=spawn(3), u=spawn(4);
                local sac=::new("scripts/skills/actives/sacrifice_ally_skill");
                a.getSkills().add(sac);
                b.setHitpoints(1);
                c.eq(sac.findHealthiestUnit([null,u,b]).getID(),u.getID(),"naked acolyte is safe and preferred to wounded");
                local nightmare=::new("scripts/companions/skills/companions_nightmare_skill");
                local hp=u.getHitpoints();
                nightmare.onDelayedEffect({User=a,TargetTile=u.getTile(),TargetID=b.getID()});
                c.eq(u.getHitpoints(),hp,"do not hit a replacement actor");
                local gaze=::new("scripts/skills/actives/orc_shaman_totem_gaze");
                a.getSkills().add(gaze);
                gaze.fireSecondShot({User=a,PrimaryTarget=null,TargetTile=b.getTile()});
                c.eq(u.getHitpoints(),hp,"no second projectile through an ally");
                T.despawnUnit(a);
                sac.onDelayedEffect({User=a});
                c.ok(!u.getSkills().hasSkill("effects.sacrificed"),"removed priest cannot fire delayed callback");
                T.despawnUnit(u);
                T.despawnUnit(b);
            });
            T.caseRun(1842,"frontier_leaders_and_risen_humans",function(c)
            {
                local owner=T.spawnUnit(root+"player",player,ar.X+2,ar.Y+6);
                owner.setStartValuesEx(["bgp_necromancer_background"],false);
                foreach (key in ["orc_skullsplitter_boss","orc_warlord","orc_bloodfang_boss","orc_mirefang_boss","barbarian_khan_boss",
                    "wildman_skald","barbarian_firstborn","barbarian_wolf_marauder","barbarian_frost_eagle_rider"])
                {
                    local path=key=="barbarian_wolf_marauder"?"humans/":"enemies/";
                    local a=T.spawnUnit(root+path+key,enemy,ar.X+5,ar.Y+6);
                    a.assignRandomEquipment();
                    a.onSpawned();
                    local pair=key=="orc_warlord" || key=="orc_skullsplitter_boss";
                    if (pair)
                    {
                        foreach (variant in ["dual","dual_axe"])
                        {
                            F.applyFrontierActor(a,{Origin="orc_skullsplitter",Kind="orc_skullsplitter",Role=key=="orc_warlord"?"warlord":key,Boss=key!="orc_warlord",Mount=""},{ScarKit=variant});
                            c.eq(a.getFlags().get("FH_ScarKit"),variant,"ordered pair "+key);
                            facing(c,a,key,"ordered");
                        }
                    }
                    else {F.frontAttributes(a,key);F.frontEquipment(a,key);}
                    foreach (side in [enemy,pet,enemy])
                    {
                        a.setFaction(side);
                        a.onUpdateInjuryLayer();
                        facing(c,a,key,"side"+side);
                    }
                    if (key in F.FrontierSpecies || key=="orc_warlord")
                    {
                        local tile=a.getTile();
                        a.kill(owner,null,::Const.FatalityType.None,true);
                        a=N.raise(owner,tile);
                        if (a==null) throw "not raised "+key;
                        facing(c,a,key,"revived");
                    }
                    T.despawnUnit(a);
                }
                T.despawnUnit(owner);
            });
            local c=T.newChecker(), at=0, step=null;
            step=function()
            {
                if (at>=species.len())
                {
                    T.finishCase(1840,"actual_coffin_ai_and_inheritance",c);
                    done();
                    return;
                }
                local key=species[at++], owner=null, raised=null, target=null, released=null, it=null;
                local clean=function()
                {
                    if (it!=null) it.setEntity(null);
                    foreach (u in [released,raised,target,owner]) if (T.isOnField(u)) T.despawnUnit(u);
                    T.waitUntilIdle(step,80);
                };
                try
                {
                    owner=T.spawnUnit(root+"player",player,ar.X+2,ar.Y+4);
                    owner.setStartValuesEx(["bgp_necromancer_background"],false);
                    local old=owner.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                    if (old!=null) owner.getItems().unequip(old);
                    local src=T.spawnUnit(root+"enemies/"+key,enemy,ar.X+5,ar.Y+4);
                    src.assignRandomEquipment();
                    src.onSpawned();
                    if (at>natural)
                    {
                        if (at>natural+kits.len()) src.makeMiniboss();
                        F.frontEquipment(src,key,at>natural+kits.len()?"dual_axe":"dual");
                    }
                    local pair=at>natural?at>natural+kits.len()?"dual_axe":"dual":null;
                    if (pair!=null) c.eq(src.getFlags().get("FH_ScarKit"),pair,"issued pair "+key);
                    facing(c,src,key,"enemy");
                    if (key=="wild_giant_spider")
                    {
                        foreach (side in [pet,enemy])
                        {
                            src.setFaction(side);
                            src.setHitpoints(20);
                            src.onUpdateInjuryLayer();
                            for (local v=0;v<4;++v) {src.applyFlyerVariant(v);facing(c,src,key,"swap"+side+"_"+v);}
                        }
                    }
                    local tile=src.getTile();
                    if (root+"enemies/"+key in NP.DirectBind) raised=src;
                    else
                    {
                        src.kill(owner,null,::Const.FatalityType.None,true);
                        raised=N.raise(owner,tile);
                        if (raised==null) throw "missing resurrection";
                    }
                    target=T.spawnUnit(root+"enemies/bandit_raider",enemy,ar.X+6,ar.Y+4,true);
                    T.lightArena();
                }
                catch(e) { c.ok(false,key+" setup "+e); clean(); return; }
                ::Time.scheduleEvent(::TimeUnit.Virtual,2050,function(tag)
                {
                    try
                    {
                        if (at>natural) c.eq(raised.getFlags().get("FH_ScarKit"),at>natural+kits.len()?"dual_axe":"dual","raised pair "+key);
                        if (!(root+"enemies/"+key in NP.DirectBind)) survey(c,raised,key,"raised",target);
                        local type=NP.getTypeForEntity(raised,false);
                        if (type==null) throw "no registered pet type";
                        it=::new("scripts/items/accessory/wardog_item");
                        it.setType(type);
                        NP.fillFromEntity(it,raised);
                        it.m.Wounds=0;
                        if (it.m.Quirks.find("scripts/skills/perks/perk_pathfinder")==null)
                            it.m.Quirks.push("scripts/skills/perks/perk_pathfinder");
                        owner.getItems().equip(it);
                        owner.getSkills().update();
                        local release=owner.getSkills().getSkillByID("actives.unleash_companion");
                        local dest=::Tactical.getTileSquare(ar.X+3,ar.Y+4);
                        if (release==null || !release.onUse(owner,dest) || !dest.IsOccupiedByActor) throw "coffin release";
                        released=dest.getEntity();
                        c.ok(released.getSkills().hasSkill("perk.pathfinder"),key+" learned perk");
                        if (T.isOnField(raised)) T.despawnUnit(raised);
                        raised=null;
                        T.lightArena();
                        if (at>natural) c.eq(released.getFlags().get("FH_ScarKit"),at>natural+kits.len()?"dual_axe":"dual","bound pair "+key);
                        survey(c,released,key,"pet",target);
                    }
                    catch(e) { c.ok(false,key+" scaling "+e); ::logInfo("[CAV_TEST][INFO] "+key+" "+e); }
                    clean();
                },null);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
