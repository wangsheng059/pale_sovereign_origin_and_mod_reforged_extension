// Weapon behavior coverage. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g194", "1.0.0", "Weapon behavior coverage");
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
    T.registerGroup(mod,"g194",{
        Title="Weapon behavior coverage", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=12, ArenaH=9, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), roster=[], i=0, step=null, included=0, excluded=0;
            foreach (kind,d in NP.TypeDefs) roster.push(kind);
            roster.sort();
            local mandatory=::split("ai_attack_default ai_attack_special ai_attack_split ai_attack_swing ai_attack_reap ai_attack_thresh ai_attack_crush_armor ai_attack_deathblow ai_attack_decapitate ai_attack_lash ai_attack_puncture ai_attack_knock_out ai_attack_splitshield ai_attack_gash ai_attack_bow ai_attack_handgonne ai_attack_throw_net ai_reload ai_defend_spearwall ai_defend_shieldwall ai_defend_riposte ai_defend_knock_back ai_rf_attack_perforate ai_rf_attack_lunge ai_rf_follow_up ai_attack_heavy_sling ai_catch_enemy ai_rattle_enemy ai_switchto_melee ai_switchto_ranged ai_engage_melee ai_engage_ranged ai_line_breaker ai_distract ai_throw_bomb pale_pet_weapon"," ");
            local classList=function(ag)
            {
                local fields={};
                foreach (b in ag.m.Behaviors) if (b!=null)fields[b.ClassName] <- b;
                return fields;
            };
            step=function()
            {
                if(i==roster.len())
                {
                    c.ok(included>=60 && excluded>=20,"substantial positive and negative coverage");
                    local hostile=T.spawnUnit(root+"enemies/zombie_knight",enemy,ar.X+5,ar.Y+4,true);
                    local temporary=T.spawnUnit(root+"bgp_undead/bgp_undead_zombie_knight",pet,ar.X+3,ar.Y+4,true);
                    foreach (x in [hostile,temporary])
                    {
                        c.ok(!S.isChampionWeaponAI(x),"not a coffin "+x.ClassName);
                        c.ok(!S.ensureChampionWeaponBehaviors(x.getAIAgent(),x),"no expansion "+x.ClassName);
                        T.despawnUnit(x);
                    }
                    T.finishCase(1940,"all_coffin_weapon_behaviors",c);
                    done();
                    return;
                }
                local kind=roster[i++], def=NP.TypeDefs[kind], name=def.Short;
                local expect=def.Category!="beast" && name!="rf_hollenhund", a=null,it=null;
                try
                {
                    a=T.spawnUnit(def.Pet,pet,ar.X+4,ar.Y+4);
                    it=::new("scripts/items/accessory/wardog_item");
                    it.setType(kind); NP.fillFromEntity(it,a);
                    a.m.IsControlledByPlayer=false;
                    a.setItem(it);a.applyCompanionScaling();
                    a.getSkills().update();
                    local ag=a.getAIAgent(), orig=classList(ag);
                    local missing=0;
                    foreach(key in mandatory) if(!(key in orig))++missing;
                    ag.onTurnStarted();
                    local actual=classList(ag), added=0, gaps="", hidden="", uniq={};
                    c.eq(S.isChampionWeaponAI(a),expect,name+" category");
                    if(expect)
                    {
                        ++included;
                        foreach (cls in mandatory)
                        {
                            if(!(cls in actual) && !(cls=="ai_reload" && "ai_rr_reload" in actual))gaps+=cls+",";
                            else if(cls in actual && ag.m.Properties.BehaviorMult[actual[cls].getID()]<=0)hidden+=cls+",";
                        }
                        c.eq(gaps,"",name+" missing "+gaps);
                        c.eq(hidden,"",name+" disabled "+hidden);
                        foreach(b in ag.m.Behaviors)
                        {
                            c.ok(!(b.getID() in uniq),name+" duplicate "+b.ClassName);
                            uniq[b.getID()] <- true;
                        }
                        c.ok(!S.ensureChampionWeaponBehaviors(ag,a),name+" idempotent");
                        foreach(k,b in orig)c.ok(k in actual && actual[k]==b,name+" preserve "+k);
                    }
                    else
                    {
                        ++excluded;
                        c.ok(!("pale_pet_weapon" in actual),name+" uses natural agent");
                    }
                    foreach(k,v in actual) if(!(k in orig))++added;
                    T.logPair(name,{category=def.Category,eligible=expect?1:0,agent=ag.ClassName,original=orig.len(),
                        count=actual.len(),added=added,initialMissing=missing,missing=gaps+"-",disabled=hidden+"-"});
                }
                catch(e)
                {
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+name+" "+e);
                    c.ok(false,name+" "+e);
                }
                if(it!=null)it.setEntity(null);
                if(T.isOnField(a))T.despawnUnit(a);
                T.waitUntilIdle(step,60);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
