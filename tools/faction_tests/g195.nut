// Coffin weapon decisions. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g195", "1.0.0", "Coffin weapon decisions");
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
    local Front=::BGP.Autopilot.Frontline;
    local trace={Unit=-1,Used="-"};
    mod.hook("scripts/skills/skill",function(q)
    {
        q.use = @(__original) function(t,free=false)
        {
            if (!free && trace.Unit>=0 && this.getContainer()!=null && this.getContainer().getActor().getID()==trace.Unit)
                trace.Used=this.getID();
            return __original(t,free);
        };
    });
    T.registerGroup(mod,"g195",{
        Title="Coffin weapon decisions", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=15, ArenaH=13, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), step=null, i=0, center=::Tactical.getTileSquare(ar.X+5,ar.Y+5);
            local cases=[
                ["zombie","winged_mace",1,"knock_out","fresh"],
                ["rf_zombie_orc_young","rondel_dagger",1,"puncture","armored"],
                ["orc_warrior","flail",1,"lash","armored"],
                ["goblin_fighter","warhammer",1,"crush_armor","armored"],
                ["skeleton_light","battle_whip",2,"disarm","fresh"],
                ["zombie_knight","military_cleaver",1,"decapitate","low"],
                ["rf_draugr_warrior","oriental/polemace",2,"knock_over","fresh"],
                ["rf_skeleton_heavy_elite","two_handed_mace",1,"strike_down","fresh"],
                ["vampire","winged_mace",1,"knock_out","retarget"],
                ["rf_draugr_hero","winged_mace",1,"knock_out","unequip"],
                ["zombie","winged_mace",1,"-","immune"],
                ["skeleton_heavy","warhammer",1,"-","bare"],
                ["orc_young","greatsword",1,"ai_attack_swing","arc"],
                ["zombie","cultist_mancatcher",2,"ai_catch_enemy","catch"],
                ["rf_draugr_hero","polehammer",2,"demolish_armor","armored"],
                ["skeleton_medium","oriental/qatal_dagger",1,"deathblow","stunned"],
                ["skeleton_medium","pale_heavy_lance",1,"pale_lance_poke","lance"],
                ["skeleton_medium","pale_heavy_lance",2,"-","dismounted"],
                ["skeleton_medium","pale_heavy_lance",2,"pale_lance_thrust","mounted"],
                ["zombie_yeoman","legendary/ph_golden_whacker",1,"ph_spin_to_win","spin"],
                ["zombie_yeoman","legendary/ph_golden_whacker",1,"ph_whack","friend"],
                ["skeleton_heavy","legendary/ph_hexe_wand",1,"ph_magic_bonk","bonk"],
                ["skeleton_heavy","legendary/ph_hexe_wand",1,"knock_out","threat"],
                ["goblin_leader","legendary/pale_fh_bat_staff",4,"pale_dark_swarm","swarm"],
                ["goblin_leader","nem_barbarian_drum",4,"nem_barbarian_drum","drum"],
                ["zombie","barbarians/drum_item",4,"drums_of_war","drum"],
                ["zombie","military_cleaver",1,"ai_attack_decapitate","lowNative"],
                ["zombie","war_bow",4,"ai_attack_bow","bow"],
                ["orc_berserker","crossbow",4,"ai_attack_bow","bolt"]
            ];
            local at=function(d,r=1)
            {
                local t=center;
                for (local j=0;j<r;++j) t=t.getNextTile(d);
                return t;
            };
            local getKind=function(key)
            {
                foreach(k,def in NP.TypeDefs) if(def.Short==key)return k;
                throw "unregistered "+key;
            };
            step=function()
            {
                if(i>=cases.len())
                {
                    T.finishCase(1950,"coffin_weapon_decisions",c); done();return;
                }
                local row=cases[i++], key=row[0], w=row[1], dist=row[2], want=row[3], mode=row[4], label=w+"_"+mode;
                local units=[], graves=[], it=null, a=null, foe=null, targets=[];
                local spawn=function(path,tile,f)
                {
                    local u=T.spawnUnit(path,f,tile.SquareCoords.X,tile.SquareCoords.Y);
                    units.push(u);graves.push(tile);
                    return u;
                };
                local enemyAt=function(tile)
                {
                    local u=spawn(root+"enemies/"+((mode=="immune" || mode=="bonk")?"unhold":"bandit_raider"),tile,enemy);
                    local body=mode=="armored"?"scripts/items/armor/coat_of_plates":
                        mode=="bare" || mode=="low"?null:"scripts/items/armor/mail_shirt";
                    if (mode!="immune" && mode!="bonk") T.equipLoadout(u,"scripts/items/weapons/two_handed_hammer",null,body,null);
                    u.getBaseProperties().Hitpoints=130;
                    u.getBaseProperties().MeleeDefense=0;
                    u.getSkills().onCombatStarted();u.getSkills().update();
                    u.setActionPoints(9); u.setFatigue(0);
                    if(mode=="stunned") u.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
                    u.setHitpoints(mode.find("low")==0?30:u.getHitpointsMax());
                    targets.push(u);return u;
                };
                try
                {
                    Front.resetState();
                    local kind=getKind(key);
                    a=spawn(NP.TypeDefs[kind].Pet,center,pet);
                    it=::new("scripts/items/accessory/wardog_item"); it.setType(kind);
                    NP.fillFromEntity(it,a);
                    a.m.IsControlledByPlayer=false;
                    a.setItem(it); a.applyCompanionScaling();
                    a.getBaseProperties().MeleeSkill=110;a.getBaseProperties().RangedSkill=105;
                    a.getBaseProperties().Stamina=150;
                    local ammo=mode=="bow"?"scripts/items/ammo/quiver_of_arrows":mode=="bolt"?"scripts/items/ammo/quiver_of_bolts":null;
                    T.equipLoadout(a,"scripts/items/weapons/"+w,ammo,"scripts/items/armor/mail_shirt",null);
                    if (mode=="mounted")M.attach(a,M.newRecord("knight_warhorse",{SkipTraits=true}));
                    a.getSkills().onCombatStarted(); a.getSkills().update();a.setActionPoints(9);a.setFatigue(0);
                    foe=enemyAt(at(2,dist));
                    if (mode=="arc" || mode=="spin" || mode=="friend") { enemyAt(at(1)); enemyAt(at(3)); }
                    if (mode=="friend")spawn(root+"enemies/bandit_raider",at(0),pet);
                    if (mode=="drum")
                        foreach (d in [0,4,5]) spawn(root+"enemies/bandit_raider",at(d,3),pet).setFatigue(35);
                    local ag=a.getAIAgent(); AI.ensureAgentBehavior(ag,true);ag.onTurnStarted();
                    T.lightArena();
                    local known=ag.getKnownOpponents();known.clear();
                    foreach (u in targets)
                    {
                        T.ensureVisible(a,u.getTile());
                        known.push({Actor=::MSU.asWeakTableRef(u),Tile=u.getTile(),TTL=6});
                    }
                    trace.Unit=a.getID(); trace.Used="-";
                    local native=want.find("ai_")==0, b=null, score=0.0, chosen="-", details="";
                    foreach(bh in ag.m.Behaviors)
                        if(bh.ClassName==(native?want:"pale_pet_weapon")) { b=bh;break; }
                    c.ok(b!=null,label+" behavior available");
                    foreach(sk in a.getSkills().m.Skills)
                        if (sk!=null && !sk.isGarbage() && sk.isActive() && sk.isAttack() && !sk.isHidden())
                            details+=sk.getID().slice(8)+"/"+(sk.isUsable()?1:0)+(sk.isAffordable()?1:0)+",";
                    local vals="";
                    if (!native && mode!="drum")
                        foreach (ss in a.getSkills().m.Skills) if (ss!=null && ss.getID() in S.PetWeaponIDs)
                            vals+=ss.getID().slice(8)+"/"+(b.ready(a,ss)?"y":"n")+(b.legal(a,ss,foe)?"y":"n")+"/"+b.value(a,ss,foe)+",";
                    local evaluated=false;
                    for(local j=0;j<100 && !evaluated;++j)evaluated=b.evaluate(a);
                    c.ok(evaluated,label+" finished evaluating");
                    score=b.getScore();
                    local sk=null;
                    try { sk=b.m.Skill; } catch (absent) {}
                    if(sk==null) try { sk=b.m.SelectedSkill; } catch (absent) {}
                    if (sk!=null && !::MSU.isNull(sk)) chosen=sk.getID();
                    local start=a.getActionPoints(),cost=sk==null?0:sk.getActionPointCost();
                    if(want=="-") c.ok(score<=0,label+" skip "+chosen);
                    else
                    {
                        c.ok(score>0,label+" score "+score);
                        if(!native)c.eq(chosen,"actives."+want,label+" chosen");
                        if(score>0)
                        {
                            if(mode=="unequip")a.getItems().unequip(a.getMainhandItem());
                            if(mode=="retarget")
                            {
                                local t=foe.getTile(); T.despawnUnit(foe);
                                spawn(root+"enemies/bandit_raider",t,pet);
                            }
                            b.m.IsFirstExecuted=false;
                            b.onExecute(a);
                            if(mode=="retarget" || mode=="unequip")
                                c.eq(a.getActionPoints(),start,label+" cancelled before AP spend");
                            else
                            {
                                c.ok(a.getActionPoints()<start,label+" action paid");
                                c.ok(trace.Used!="-",label+" dispatched");
                                if (!native) c.eq(trace.Used,chosen,label+" used the chosen weapon action");
                            }
                        }
                    }
                    T.logPair(label,{kind=key,choice=chosen,score=score,ap=start-a.getActionPoints(),cost=cost,
                        used=trace.Used,values=vals+"-",skills=details+"-",agent=ag.ClassName});
                }
                catch (err)
                {
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+label+" "+err);
                    c.ok(false,label+" "+err);
                }
                T.waitUntilIdle(function(){
                    if(it!=null)it.setEntity(null);
                    foreach (u in units) if(T.isOnField(u)) T.despawnUnit(u);
                    foreach (t in graves) if (t!=null && t.IsEmpty) T.clearTile(t);
                    T.waitUntilIdle(step,80);
                },250);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
