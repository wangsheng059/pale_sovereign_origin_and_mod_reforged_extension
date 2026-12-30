// Bind live hostile undead and inspect their skills after release. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g193", "1.0.0", "Coffin and AI lifecycle");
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
    local slot=::Const.ItemSlot.Accessory, compat=::AC_PH_Compat, current=null;
    local list=function(a,fields,pre)
    {
        local race="",perk="",active="",gear="",other="";
        foreach(sk in a.getSkills().m.Skills)
        {
            if (sk==null || sk.isGarbage()) continue;
            local name=sk.getID();
            if(sk.isType(types.Perk))perk+=name+",";
            else if(sk.isType(types.Racial))race+=name+",";
            else if(sk.isType(types.Active))
            {
                local it=null;
                try { it=sk.getItem(); }catch(err){}
                if(it!=null && !::MSU.isNull(it)) gear+=name+",";
                else active+=name+",";
            }
            else if(name.find("terrain.")!=0 && name.find("special.")!=0)other+=name+",";
        }
        fields[pre+"Race"] <- race+"-";fields[pre+"Perk"] <- perk+"-";fields[pre+"Active"] <- active+"-";
        fields[pre+"Gear"] <- gear+"-";fields[pre+"More"] <- other+"-";
    };
    local strip=compat.stripEnemySkills;
    compat.stripEnemySkills=function(a)
    {
        if(current!=null){++current.stripped;list(a,current,"template");}
        local v=strip.call(this,a);
        if(current!=null)list(a,current,"clean");
        return v;
    };
    T.registerGroup(mod,"g193",{
        Title="Binding hostile undead", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=12, ArenaH=9, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local rows=[], c=T.newChecker(), ix=0, step=null;
            foreach (k in ::split("zombie zombie_bodyguard zombie_yeoman zombie_yeoman_bodyguard zombie_knight zombie_knight_bodyguard zombie_nomad zombie_nomad_bodyguard zombie_treasure_hunter zombie_player skeleton_light skeleton_medium skeleton_medium_polearm skeleton_heavy skeleton_heavy_bodyguard skeleton_heavy_polearm skeleton_priest vampire vampire_low black_pyramid_mummy lesser_flesh_golem lesser_flesh_golem_unarmed lesser_flesh_golem_unarmed_bodyguard greater_flesh_golem rf_draugr_hero rf_draugr_huskarl rf_draugr_huskarl_bodyguard rf_draugr_shaman rf_draugr_thrall rf_draugr_thrall_bodyguard rf_draugr_warrior rf_draugr_warrior_bodyguard rf_hollenhund rf_skeleton_centurion rf_skeleton_decanus rf_skeleton_legatus rf_skeleton_heavy_elite rf_skeleton_heavy_elite_bodyguard rf_skeleton_medium_elite rf_skeleton_medium_elite_polearm rf_vampire_lord rf_zombie_hero rf_zombie_hero_bodyguard rf_zombie_orc_young rf_zombie_orc_young_bodyguard rf_zombie_orc_warrior rf_zombie_orc_warrior_bodyguard rf_zombie_orc_berserker rf_zombie_orc_warlord rr_skeleton_ancient rr_skeleton_warrior rr_skeleton_skullwarrior rr_skeleton_executioner rr_skeleton_chief rr_skeleton_archer rr_skeleton_berserker rr_skeleton_ash vampiric_bat rf_draugr_frost_raven pale_barrow_crows"," ")) rows.push([k,false]);
            foreach (k in ::split("black_pyramid_mummy rf_draugr_hero rf_skeleton_legatus rf_skeleton_heavy_elite rf_vampire_lord rf_zombie_hero rf_zombie_hero_bodyguard rr_skeleton_skullwarrior rr_skeleton_executioner rr_skeleton_chief rr_skeleton_berserker rr_skeleton_ash vampiric_bat"," ")) rows.push([k,true]);
            step=function()
            {
                if(ix==rows.len())
                {
                    compat.stripEnemySkills=strip;
                    T.finishCase(1930,"hostile_undead_binding",c);
                    done();
                    return;
                }
                local job=rows[ix++], name=job[0], champ=job[1], label=(champ?"champ_":"plain_")+name;
                local owner=null,src=null,it=null,released=null,fields={stripped=0,stage="setup"};
                local cleanup=function()
                {
                    current=null;
                    if(it!=null)it.setEntity(null);
                    foreach(u in [released,src,owner]) if(T.isOnField(u)) T.despawnUnit(u);
                    T.logPair(label,fields);
                    T.waitUntilIdle(step,60);
                };
                try
                {
                    owner=T.spawnUnit(root+"player",player,ar.X+2,ar.Y+4);
                    owner.setStartValuesEx(["bgp_necromancer_background"],false);
                    local old=owner.getItems().getItemAtSlot(slot);
                    if(old!=null)owner.getItems().unequip(old);
                    local sc=owner.getSkills();
                    if(!sc.hasSkill("perk.bgp_necro_grandmaster"))sc.add(::new("scripts/skills/perks/perk_bgp_necro_grandmaster"));
                    if(!sc.hasSkill("actives.bgp_necro_bind"))sc.add(::new("scripts/skills/actives/bgp_necro_bind_skill"));
                    sc.update();owner.setActionPoints(9);owner.setFatigue(0);
                    local bind=sc.getSkillByID("actives.bgp_necro_bind");
                    src=T.spawnUnit(root+"enemies/"+name,enemy,ar.X+5,ar.Y+4);
                    if(champ)src.makeMiniboss();
                    src.assignRandomEquipment();src.onSpawned();src.getSkills().update();src.setHitpoints(1);
                    T.lightArena();T.ensureVisible(owner,src.getTile());
                    fields.req <- NP.requiresBind(src)?1:0;
                    fields.champion <- src.m.IsMiniboss?1:0;
                    fields.permit <- bind.canCommand(owner,src)?1:0;
                    fields.kind <- NP.getTypeForEntity(src,false);
                    local key=compat.getChampionKey(src);
                    fields.key <- key!=null?key:"none";
                    list(src,fields,"enemy");
                    fields.stage="bind";
                    if(!bind.onUse(owner,src.getTile()))
                    {
                        fields.stage="unavailable";c.ok(false,label+" direct binding refused");cleanup();return;
                    }
                    fields.stage="item";
                    it=owner.getItems().getItemAtSlot(slot);
                    if(it==null)throw "missing item";
                    local qs="";
                    foreach(q in it.m.Quirks)qs+=q+",";
                    fields.fromItem <- qs+"-";
                    c.ok(qs.find("ac_ph_champion_")==null,label+" no new capture perk");
                    // Model items from a prior save. The inherited perk should be dropped,
                    // while genuine pet training and the injury are restored in order.
                    if(key!=null)it.m.Quirks.push(compat.getChampionQuirkScript(key));
                    local keepOverwhelm=name=="zombie_knight";
                    if(keepOverwhelm)it.m.Quirks.push("scripts/skills/perks/perk_overwhelm");
                    local earned="scripts/skills/perks/perk_pathfinder";
                    if(it.m.Quirks.find(earned)==null)it.m.Quirks.push(earned);
                    local release=sc.getSkillByID("actives.unleash_companion");
                    if(release==null)throw "missing release";
                    fields.stage="release";
                    // End the release cooldown only in this probe, keeping the captured item.
                    release.onCombatFinished();
                    owner.setFatigue(0);owner.setActionPoints(9);
                    sc.update();
                    local dest=::Tactical.getTileSquare(ar.X+3,ar.Y+4);
                    current=fields;
                    if(!release.onUse(owner,dest) || !dest.IsOccupiedByActor)throw "not released";
                    released=dest.getEntity();
                    current=null;
                    fields.pet <- released.ClassName;
                    fields.sp <- compat.petSpecies(released);
                    released.getSkills().update();
                    list(released,fields,"final");
                    fields.stage="done";
                    c.ok(released.getSkills().hasSkill("perk.pathfinder"),label+" earned perk");
                    c.ok(fields.stripped>0,label+" cleaned");
                    local sk=released.getSkills();
                    c.ok(!sk.hasSkill("racial.champion") && fields.finalMore.find("ac_ph_champion_")==null,label+" no enemy champion buffs");
                    fields.tarnished <- sk.hasSkill("trait.hsc_tarnished_champion")?1:0;
                    c.eq(fields.tarnished,fields.champion,label+" captured champion lineage");
                    foreach (q in it.m.Quirks)
                    {
                        c.ok(q.find("ac_ph_champion_")==null,label+" legacy cleanup");
                        if(q.find("scripts/skills/injury_permanent/")==0)
                            c.ok(sk.hasSkill(::new(q).getID()),label+" keeps injury");
                    }
                    foreach (s in sk.query(types.Perk))
                        c.ok(s.getID()=="perk.pathfinder" || keepOverwhelm && s.getID()=="perk.overwhelm",label+" unexpected "+s.getID());
                    if(keepOverwhelm)c.ok(sk.hasSkill("perk.overwhelm"),"do not replace earned perk");
                    if(name.find("rf_zombie_orc_")==0)c.ok(sk.hasSkill("actives.rf_zombie_orc_bite"),label+" bite");
                    if(name=="rf_vampire_lord")c.ok(sk.hasSkill("actives.rf_sanguine_curse"),label+" curse");
                    if(name=="skeleton_priest")c.ok(sk.hasSkill("actives.miasma") && sk.hasSkill("actives.horror"),"priest");
                    if(name=="rf_draugr_shaman")c.ok(!sk.hasSkill("actives.rf_ancestral_summons"),"no enemy reinforcement");
                    if(name=="rf_hollenhund")c.ok(sk.hasSkill("actives.rf_ethereal_bite"),"ethereal bite");
                    if(name.find("skeleton")!=null)c.ok(sk.hasSkill("racial.skeleton"),"skeleton passive "+label);
                }
                catch(e)
                {
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+label+" "+fields.stage+" "+e);
                    c.ok(false,label+" "+fields.stage+" "+e);
                }
                cleanup();
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
