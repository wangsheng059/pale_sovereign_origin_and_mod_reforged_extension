local mod = ::Hooks.register("z_tmp_cavalry_test_g105", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g105",{
        Title="Faction world 105", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local A=M.Traits;
            T.caseRun(1051,"test_1051_species",function(c)
            {
                c.eq(A.Registry.len(),75,"trait count");
                c.eq(A.Pools.len(),18,"families, forms, flight, acquired");
                local n=0;
                foreach (mid,def in M.Mounts)
                {
                    local plain=M.newRecord(mid,{SkipTraits=true});
                    c.eq(plain.DurMax,def.Durability,mid+" base");
                    c.eq(plain.Traits,"",mid+" skipped");
                    foreach(d in A.Pools[def.Family])
                    {
                        local r=M.newRecord(mid,{Traits=d.Key+","+d.Key,Victories=7,LastTraitDay=110,Trained=true});
                        local o=M.unpack(M.pack(r));
                        c.ok(r.Traits==d.Key && o.Traits==d.Key && o.Trained && o.Victories==7 && o.LastTraitDay==110,mid+" roundtrip "+d.Key);
                        c.ok(o.DurMax==M.getMaxDurability(o) && o.Dur==o.DurMax,mid+" max "+d.Key);
                        ++n;
                    }
                    local elite=M.newRecord(mid,{Source="enemy",TraitChampion=true});
                    c.ok(!elite.Champ && !("TraitChampion" in elite) && A.Registry[A.index(elite).Keys[0]].Pool==def.Family,mid+" elite");
                }
                c.eq(n,M.Mounts.len()*4,"every species");
                c.eq(M.newRecord("warhorse",{Source="raised_temp"}).Traits,"","empty temporary");
                c.eq(M.newRecord("bone_warhorse",{Source="raised_temp",Traits="living_stout"}).Traits,"living_stout","temporary preserves");
                c.eq(M.newRecord("warhorse",{Source="spectral_recondense"}).Traits,"","empty spectral");
                c.eq(M.newRecord("warhorse",{Traits="living_nimble,living_stout,living_old_wound,undead_leaden,fly_tailwind"}).Traits,"living_nimble","conflicts");
                c.eq(M.newRecord("hellhound",{Traits="undead_miasma"}).Traits,"","immunity");
                local old=M.newRecord("warhorse",{Traits="horse_hot_charge,living_stout",Victories=8,Trained=true,LastTraitDay=45});
                local b=M.deriveMount(old,"bone_warhorse","bone_bound");
                c.eq(b.Traits,"horse_hot_charge,undead_leaden","rebirth");
                c.ok(b.UID==old.UID && b.Victories==8 && b.Trained && b.LastTraitDay==45,"history");
                local veteran=M.newRecord("warhorse",{Traits="living_skittish,horse_steady_ranks",Victories=14});
                veteran.Dur=veteran.DurMax/2;
                c.ok(A.win(veteran) && !A.win(veteran) && veteran.Traits=="horse_steady_ranks,acq_veteran" && !veteran.Trained,"veteran");
                c.ok(::Math.abs(veteran.Dur*2-veteran.DurMax)<=2,"same ratio");
                local wolf=M.Mounts.dire_mount_wolf;
                c.eq(A.petRoll(wolf,["quirk.healthy","scripts/companions/quirks/companions_good_boy","quirk.regenerative"],false),"wolf_pack_bond,living_stout","pet priority");
                c.eq(A.petRoll(M.Mounts.hellhound,["scripts/skills/bgp_quirks/bgp_quirk_soul_siphon","quirk.bgp_rot_stench"],false),"hound_cold_flame","hound");
                c.eq(A.petRoll(M.Mounts.giant_spider,["scripts/companions/quirks/companions_poisonous"],false),"spider_sticky_silk","actual script");
                local pet=M.newRecord("warhorse",{Traits="horse_spear_shy",Trained=true}), meta={};
                A.remove(pet,"horse_spear_shy");
                A.petMeta(pet,meta);
                c.ok(meta.tt=="1" && meta.tr=="-" && meta.tu==pet.UID,"trained empty");
            });
            T.caseRun(1052,"test_1052_weighted_generation",function(c)
            {
                foreach (row in [["warhorse",{},"ordinary"],["royal_pegasus",{},"high"],["bone_warhorse",{Source="forge",ForgeTier=3},"forge"],["warhorse",{Champ=true},"champion"],["bone_dragon",{},"elite"]])
                {
                    local id=row[0],opts=row[1],cat=row[2],def=M.Mounts[id],q=A.Quality[cat];
                    local nums=[0,0,0],bad=0,mixed=0,positive=0,invalid=0,mask={Source="shop",Champ=false},fam=0;
                    foreach(k,v in opts) mask[k] <- v;
                    c.eq(A.quality(def,mask,opts),cat,cat+" tier");
                    for (local i=0;i<10000;i++)
                    {
                        local text=A.roll(def,mask,opts), keys=A.index({Traits=text}).Keys;
                        nums[keys.len()]++;
                        if (keys.len()==0) continue;
                        local first=A.Registry[keys[0]];
                        if (keys.len()==1 && first.Pool==def.Family) ++fam;
                        if ((q[5] && (first.Polarity!=0 || first.Pool!=def.Family)) || (keys.len()==2 && (first.Pool!=def.Family || A.Registry[keys[1]].Pool==def.Family))) ++invalid;
                        foreach (k in keys)
                        {
                            if (A.Registry[k].Polarity==2) ++bad;
                            else if (A.Registry[k].Polarity==1) ++mixed;
                            else ++positive;
                        }
                        if (A.clean(def,text)!=text) ++invalid;
                    }
                    c.ok(invalid==0 && (!q[5] || bad+nums[0]==0),cat+" selection "+invalid);
                    c.ok(::Math.abs(nums[0]-100*q[0])<250 && ::Math.abs(nums[2]-100*(100-q[1]))<250,cat+" weights");
                    if (!q[5]) c.ok(::Math.abs(fam*10-nums[1]*7)<nums[1]/2,cat+" family");
                    T.logPair("trait_counts",{kind=cat,zero=nums[0],one=nums[1],two=nums[2],positive=positive,mixed=mixed,negative=bad,own=fam});
                }
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
