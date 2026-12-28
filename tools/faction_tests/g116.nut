local mod = ::Hooks.register("z_tmp_cavalry_test_g116", "1.0.0", "Faction combat 116");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g116",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_116",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local A=M.Traits,Fly=S.Flight;
                local N=::BGP.Necro, np=::BGP.NecroPet,hc=::HumanSlaveCapture;
                local units=["pale_barrow_crows","rf_draugr_frost_raven","vampiric_bat","bp_gargoyle"];
                foreach(i,key in units) T.caseRun(1161+i,"test_"+(1161+i)+"_direct_vs_raised",function(c)
                {
                    local owner=spawn("player",pc,2*i,1);
                    owner.setStartValuesEx(["bgp_necromancer_background"],false);
                    local gear=owner.getItems(), slot=::Const.ItemSlot.Accessory;
                    local occupied=gear.getItemAtSlot(slot);
                    if(occupied!=null) gear.unequip(occupied);
                    local s=owner.getSkills();
                    if(!s.hasSkill("perk.bgp_necro_grandmaster")) s.add(::new("scripts/skills/perks/perk_bgp_necro_grandmaster"));
                    if(!s.hasSkill("actives.companions_tame")) s.add(::new("scripts/companions/player/companions_tame"));
                    local sk=s.getSkillByID("actives.companions_tame");
                    local corpseUnit=spawn("enemies/"+key,enemy,2*i,2);
                    local tile=corpseUnit.getTile();
                    c.ok(!hc.isCapturable(corpseUnit,owner),"no human "+key);
                    corpseUnit.kill(owner,null,::Const.FatalityType.None,true);
                    local corpse=N.getCorpse(tile),plan=corpse==null?null:N.getRaisePlan(owner,corpse);
                    local target=spawn("enemies/"+key,enemy,2*i+1,1);
                    if(Fly.isAirborne(target)) Fly.landActor(target,"reset",null,0);
                    target.setHitpoints(1);
                    T.ensureVisible(owner,target.getTile());
                    local legal=sk.onVerifyTarget(owner.getTile(),target.getTile()), typ=::Const.Companions.resolveTameType(target,owner);
                    local roll=::BGP.Tame.calcChancePct,success=false;
                    if(legal)
                    {
                        ::BGP.Tame.calcChancePct=function(a,t){return 100.0;};
                        try {success=sk.onUse(owner,target.getTile());} catch(e) {::BGP.Tame.calcChancePct=roll;throw e;}
                        ::BGP.Tame.calcChancePct=roll;
                    }
                    local item=gear.getItemAtSlot(slot);
                    T.logPair("direct_undead",{key=key,corpse=corpse==null?0:1,plan=plan==null?"none":S.scriptBase(plan.Script),type=typ==null?-1:typ,tamed=success?1:0,actual=item==null?-1:item.getType()});
                    if (key!="bp_gargoyle") c.ok(success && item!=null && typ==item.getType(),"direct "+key);
                    else c.ok(!success && typ==null,"stone");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
