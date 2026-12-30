local mod = ::Hooks.register("z_tmp_cavalry_test_g100", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.tactical_combat_result_screen_onLeavePressed = @(__original) function()
    {
        local ts=this;
        ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){ __original.call(ts); },null);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g100",{
        Title="Faction world 100", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local role="goblin_king_boss", expected=31;
            local friendly=::Const.Faction.Player, enemy=::Const.Faction.Enemy;
            S.set("IntroPending",0);
            local scourge=role=="skeleton_priest";
            S.set("Oath",scourge?S.Oath.Scourge:S.Oath.Champion);
            S.set("PendingSoul",0);
            local chief=S.chief(), pet=S.mainPet(), N=::BGP.Necro, pid=S.petID(pet), chains=S.countItems("misc.pale_chain");
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            local title="", victimID=0;
            T.startFlatCombat(world,"Pale_soul_gate",[dummy],function(ts)
            {
                T.caseRun(1001,"test_1001_new_soul_source",function(c)
                {
                    local ar=T.prepareFlatArena(14,9), x=ar.X+3, y=ar.Y+3;
                    T.placeAt(chief,x,y);
                    c.ok(pet!=null && chains>0 && S.Battle!=null,"mentor equipped");
                    c.ok(!S.isDeployed(pet) && S.canMarkSoul(),"no champion deployment required");
                    local chain=chief.getSkills().getSkillByID("actives.pale_soul_chain");
                    c.ok(chain!=null && !chain.isHidden(),"chain is present without test injection");
                    chief.getSkills().update();
                    chief.setActionPoints(4);
                    chief.setFatigue(0);
                    local troop=null, fixed=true;
                    if (scourge)
                    {
                        fixed=false;
                        troop={Script="scripts/entity/tactical/enemies/skeleton_priest"};
                    }
                    else if (role=="scout" || role=="eagle")
                    {
                        fixed=false;
                        local hub=F.hubs(role=="scout"?"north":"south")[0];
                        local u=F.unit(hub,role,role=="scout"?"royal_pegasus":"desert_eagle",role=="scout");
                        troop=F.troop(hub,u,enemy);
                    }
                    else foreach (kind in ["court","north","south"])
                    {
                        local h=F.hubs(kind)[0];
                        foreach (u in h.Roster) if (u.Boss && u.Role==role) troop=F.troop(h,u,enemy);
                    }
                    if (troop==null) throw "no source "+role;
                    local victim=T.spawnUnit(troop.Script,enemy,x+3,y+1,false);
                    if (!scourge) ::Tactical.Entities.setupEntity(victim,troop);
                    local tile=victim.getTile();
                    title=victim.getName(); victimID=victim.getID();
                    if (!scourge) c.eq(S.soulSpeciesOfActor(victim),expected,"profile "+role);
                    c.ok(!S.canMarkEnemy(victim),"healthy rejected");
                    victim.setHitpoints(1);
                    S.hintSoulElite(victim);
                    local hint=victim.getSkills().getSkillByID("effects.pale_soul_elite");
                    if (!scourge) c.ok(hint!=null && hint.getDescription().find(S.Souls[expected].Name)!=null,"target tooltip matches soul");
                    c.ok(S.canMarkEnemy(victim) && chain.onVerifyTarget(chief.getTile(),tile),"select at 1 HP");
                    c.ok(chain.isUsable() && chain.use(tile),"cast with last 4 AP");
                    c.eq(chief.getActionPoints(),0,"spent four AP");
                    c.eq(chief.getFatigue(),16,"spent sixteen fatigue");
                    c.ok(S.Battle.Mark!=null && S.Battle.Mark.Target==victimID,"correct actor");
                    c.ok(scourge?S.Battle.Mark.Recruit.Class=="hex":S.Battle.Mark.Species==expected,"correct reward");
                    chief.setActionPoints(9);
                    c.ok(!chain.isUsable(),"one use despite restored AP");
                    if (fixed) c.ok(S.Battle.Mark.Champion,"legendary champion flag");
                    c.eq(S.countItems("misc.pale_chain"),chains,"no fee before infusion");
                    victim.kill(chief,null,scourge?::Const.FatalityType.None : ::Const.FatalityType.Decapitated,true);
                    local corpse=N.getCorpse(tile);
                    c.ok(S.Battle.Mark.Captured,"kill registered");
                    if (scourge)
                        c.ok(corpse!=null && N.getRaisePlan(chief,corpse)==null && N.raise(chief,tile)==null,"no temporary revival");
                    else if (fixed)
                        c.ok(corpse==null || !corpse.IsHeadAttached,"decapitated or absent remains");
                });
                T.finishCombatAndContinue(ts);
            },function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,340,function(_)
                {
                    T.caseRun(1002,"test_1002_victory_infusion",function(c)
                    {
                        c.eq(S.countItems("misc.pale_chain"),chains,"no payment before confirmation");
                        if (scourge)
                        {
                            local roster=::World.getPlayerRoster(), start=roster.getSize(), list=S.soulboundPending();
                            c.ok(list.len()==1 && list[0].Class=="hex","one waiting hex");
                            S.recruitSoulbound(0);
                            S.recruitSoulbound(0);
                            c.eq(roster.getSize(),start+1,"one recruit without replay");
                            c.eq(S.soulboundPending().len(),0,"consumed pending record");
                            c.eq(S.countItems("misc.pale_chain"),chains-1,"exactly one chain for recruitment");
                            return;
                        }
                        c.ok(S.get("PendingSoul")==pid && S.get("SoulSpecies")==expected,"postbattle stored "+S.get("PendingSoul")+"/"+S.get("SoulSpecies"));
                        c.ok(S.canUseSoul() && S.canDevour(pet),"eligible");
                        c.ok(S.resolveSoul("soul"),"devour");
                        c.ok(S.petGet(pet,"Species."+expected)==1 && S.petGet(pet,"Devours")==1,"one soul");
                        c.ok(!S.resolveSoul("soul") && S.get("PendingSoul")==0,"no replay");
                        c.eq(S.countItems("misc.pale_chain"),chains-1,"exactly one chain");
                        T.logPair("soul_infusion",{role=role,actor=victimID,kind=expected,held=S.petGet(pet,"Species."+expected),left=S.countItems("misc.pale_chain")});
                    });
                    done();
                },null);
            });

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
