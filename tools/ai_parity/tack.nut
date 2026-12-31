// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63tack", "1.0.0", "AI parity: tack");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    /*ROSTER_HELPERS*/
    T.registerGroup(mod, "g63tack", {
        Title = "AI parity: tack",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local c=T.newChecker(), jobs=[], at=0, record=0, advance=null, sortedKeys=function(t)
            {
                local keys=[];
                foreach (k,_ in t) keys.push(k);
                keys.sort();
                return keys;
            };
            local mounts=sortedKeys(M.Mounts), saddles=sortedKeys(M.Armors), traits=sortedKeys(M.Traits.Registry);
            foreach (id in mounts) jobs.push(["mount/"+id,id,"",""]);
            foreach (id in saddles)
            {
                local found=false;
                foreach (mid in mounts) if (M.checkArmor(mid,id)==null)
                {
                    jobs.push(["saddle/"+id,mid,id,""]);found=true;break;
                }
                c.ok(found,"usable saddle "+id);
            }
            foreach (id in traits)
            {
                local found=false;
                foreach (mid in mounts) if (M.Traits.canAdd(M.Mounts[mid],[],id))
                {
                    jobs.push(["mount_trait/"+id,mid,"",id]);found=true;break;
                }
                c.ok(found,"allowed trait "+id);
            }
            local hero=T.spawnUnit("scripts/entity/tactical/player",::Const.Faction.Player,_arena.X+8,_arena.Y+7);
            hero.setStartValuesEx(["sellsword_background"],false);
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword");
            hero.m.IsControlledByPlayer=true;hero.enableAIControl();
            advance=function()
            {
                for (local j=0;j<4 && at<jobs.len();++j,++at)
                {
                    local job=jobs[at], mid=job[1], armor=job[2], trait=job[3];
                    ::logInfo("[AI_SCOPE] "+job[0]);
                    local path=M.Mounts[mid].Undead?"enemies/skeleton_medium":"humans/barbarian_chosen";
                    local u=T.spawnUnit("scripts/entity/tactical/"+path,::Const.Faction.Enemy,_arena.X+5,_arena.Y+5);
                    T.equipLoadout(u,"scripts/items/weapons/arming_sword");
                    local spec={SkipTraits=true,Traits=trait};
                    if (armor!="") {spec.Armor <- armor;spec.ArmorVal <- M.Armors[armor].Armor;}
                    local rec=M.newRecord(mid,spec);
                    M.attach(u,rec,{Unit="",IsEnemyMount=true});
                    u.getSkills().update();
                    local st=M.getState(u);
                    c.ok(st!=null && st.Riding,job[0]+" attached");
                    if (armor!="") c.eq(st.Record.ArmorVal,spec.ArmorVal,job[0]+" mounted armor");
                    if (trait!="") c.ok(M.Traits.hasTrait(st.Record,trait),job[0]+" applied");
                    local function sample(label,variant)
                    {
                        exportSheet(hero,u,record);
                        local charge=M.chargeCost(st,u);
                        T.logPair(job[0]+label,{record=record++,variant=variant,mount=mid,saddle=armor==""?"-":armor,
                            dur=st.Record.Dur,sad=st.Record.ArmorVal,size=S.FH.bodySize(u),
                            mass=M.getEntityMass(u),maxFat=st.MountFatMax,rec=st.MountFatRec,
                            chargeFat=charge==null?-1:charge.MountFatigue,chargeAP=charge==null?-1:charge.AP,
                            range=charge==null?0:M.chargeRange(st,u),air=S.Flight.isAirborne(u)?1:0,
                            canCharge=u.getSkills().hasSkill("actives.pale_mounted_charge")?1:0});
                    }
                    sample("",0);
                    local flying=S.Flight.isFlyingMount(mid);
                    if (flying)
                    {
                        S.Flight.enterAirborne(u,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="test"});
                        u.getSkills().update();
                        c.ok(S.Flight.isAirborne(u),"airborne "+job[0]);
                        sample("/air",1);
                    }
                    if (armor!="")
                    {
                        st.Record.ArmorVal=0;u.getSkills().update();
                        sample("/broken",2);
                    }
                    if (flying) S.Flight.landActor(u,"active");
                    M.detach(u);
                    T.despawnUnit(u);
                }
                if (at<jobs.len()) {T.waitUntilIdle(advance,30);return;}
                hero.cancelAIControl();T.despawnUnit(hero);
                c.eq(at,mounts.len()+saddles.len()+traits.len(),"all samples");
                T.finishCase(638,"mount_sheets",c);
                _done();
            };
            advance();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
