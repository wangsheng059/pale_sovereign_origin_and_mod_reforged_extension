local mod = ::Hooks.register("z_tmp_cavalry_test_g120", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g120",{
        Title="Faction world 120", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local groups=["skeleton","archer","zombie","ghost","sb_legion","sb_knight","sb_barrow","sb_hex","sb_blood"];
            local negative=["vertigo","zombie_holy_dread","archer_shaky_wrist","ghost_sanctum_burn","sb_soul_burn"];
            local keys={}, names={}, suffixes=0;
            T.caseRun(1201,"test_1201_pool_contract",function(c)
            {
                foreach(key,d in M.Traits.Registry)
                {
                    names[d.Name] <- true;
                    if ("UndeadName" in d && d.UndeadName!=null) names[d.UndeadName] <- true;
                }
                foreach (family in groups)
                {
                    local seen={}, pool=S.traitPoolForKind(family);
                    foreach (file in pool)
                    {
                        local sk=::new("scripts/skills/traits/"+file), id=sk.getID();
                        c.ok(!(id in seen),"no duplicate "+family+" "+id);
                        seen[id] <- true;
                        if (id.find("trait.pale_")!=0) continue;
                        local key=sk.m.PaleKey, def=S.UndeadTraits[key];
                        c.eq("trait.pale_"+key,id,"stable id "+key);
                        c.ok(id in S.UndeadTraitTitles || key.find("sb_")==0,"title "+id);
                        if (!(key in keys))
                        {
                            c.ok(!(def.Name in names),"unique name "+def.Name);
                            names[def.Name] <- true;
                            c.ok(def.Effects.len()>0 && sk.getTooltip().len()>=def.Effects.len(),"effects "+key);
                            keys[key] <- file;
                        }
                        if (negative.find(key)!=null) c.ok(S.isNegativeUndeadTrait(id),"new negative "+id);
                    }
                    if (family.find("sb_")==0)
                    {
                        local cls=family.slice(3), list=S.SoulboundSignatureTraits[cls];
                        c.eq(list.len(),6,"threefold signature");
                        foreach(id in list) c.ok(id in seen,"signature in pool "+id);
                    }
                    if (family in S.UndeadOriginTraitBias)
                    {
                        local biases=S.UndeadOriginTraitBias[family];
                        c.eq(biases.len(),25,"origins "+family);
                        foreach(i,list in biases) foreach(id in list) if(id.find("trait.pale_")==0)
                            c.ok(id in seen,"valid bias "+family+" "+i+" "+id);
                    }
                    T.logPair("trait_pool",{family=family,choices=seen.len()});
                }
                c.eq(keys.len(),89,"distinct random entries");
                c.eq(S.UndeadTraits.len(),95,"including six specials");
                local fresh=["old_saddle","sky_watcher","vertigo","zombie_bulwark_mass","zombie_crooked_neck","zombie_holy_dread","skel_pole_hand","skel_dune_marrow","skel_tight_rein","archer_wing_clipper","archer_heavy_draw","archer_shaky_wrist","ghost_mist_shield","ghost_phase_ride","ghost_sanctum_burn","sb_legion_anti_cav","sb_knight_old_steed","sb_barrow_giant_bane","sb_hex_blight_gaze","sb_blood_night_wing","sb_soul_burn"];
                foreach(key in fresh)
                {
                    local id="trait.pale_"+key;
                    c.ok(key in keys && id in S.UndeadTraitTitles,"new title");
                    c.eq(S.isNegativeUndeadTrait(id),negative.find(key)!=null,"polarity");
                    foreach(other in S.UndeadTraits[key].Excluded)
                    {
                        local opposite=S.UndeadTraits[other.slice(11)];
                        c.ok(opposite.Excluded.find(id)!=null,"mutual "+key);
                    }
                }
                foreach(key,def in S.UndeadTraits) foreach(id in def.Excluded)
                    if (id.find("trait.pale_")==0)
                        c.ok(S.UndeadTraits[id.slice(11)].Excluded.find("trait.pale_"+key)!=null,"bilateral "+key);
                c.eq(S.NecroMasteryNegFilterPct,50,"mastery");
                c.eq(S.SoulboundTraitBiasMult,3,"signature");
            });
            T.caseRun(1202,"test_1202_permanent_rolls",function(c)
            {
                foreach(family in ["skeleton","archer","zombie","ghost"])
                {
                    local a=family=="ghost"?S.createGhost(false):S.createUndead(family,null,false);
                    c.ok(a!=null && a.getPerkTree().getPerkGroups().len()>0,"generated "+family);
                    local before=S.uevtPositiveTraitCount(a), normal=S.addUndeadTraits(a,family,3,true,true);
                    local counted=normal.filter(@(_,sk) S.isCountedPositiveUndeadTrait(sk.getID())).len();
                    c.ok(normal.len()>0 && normal.len()<=3,"forced positive "+family);
                    c.eq(S.uevtPositiveTraitCount(a),before+counted,"positive count "+family);
                    c.ok(S.uevtPositiveTraitCount(a)<=3,"positive cap "+family);
                    foreach(sk in normal) c.ok(!S.isNegativeUndeadTrait(sk.getID()),"excluded "+family);
                }
                foreach(cls in ["legion","knight","barrow","hex","blood"])
                {
                    local a=S.createUndead("skeleton",null,false), sks=a.getSkills();
                    a.getFlags().set("PaleSoulbound",cls);
                    local before=S.uevtPositiveTraitCount(a),traits=S.addUndeadTraits(a,"sb_"+cls,3,false,true);
                    local counted=traits.filter(@(_,sk) S.isCountedPositiveUndeadTrait(sk.getID())).len();
                    c.ok(traits.len()>0 && traits.len()<=3 && S.uevtPositiveTraitCount(a)==before+counted && S.uevtPositiveTraitCount(a)<=3 && S.originBiasTraitsFor(a).len()==6,"generated "+cls);
                    foreach(sk in traits) c.ok(!S.isNegativeUndeadTrait(sk.getID()),"purged "+cls);
                }
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
