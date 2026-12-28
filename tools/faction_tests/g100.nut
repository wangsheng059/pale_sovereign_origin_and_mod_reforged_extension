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
            S.set("Oath",S.Oath.Champion);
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
                    local dst=::Tactical.getTileSquare(x+1,y);
                    if (!dst.IsEmpty) T.clearTile(dst);
                    local free=chief.getSkills().getSkillByID("actives.unleash_companion");
                    c.ok(free!=null && pet!=null && chains>0 && S.Battle!=null,"mentor and living encounter");
                    if (!S.isDeployed(pet)) free.onUse(chief,dst);
                    c.ok(S.isDeployed(pet) && S.canMarkSoul(),"actual deployed guard");
                    local chain=::new("scripts/skills/actives/pale_soul_chain");
                    if (!chief.getSkills().hasSkill(chain.getID())) chief.getSkills().add(chain);
                    chain=chief.getSkills().getSkillByID(chain.getID());
                    chief.getSkills().update();
                    chief.setActionPoints(9);
                    chief.setFatigue(0);
                    local troop=null, fixed=true;
                    if (role=="scout" || role=="eagle")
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
                    ::Tactical.Entities.setupEntity(victim,troop);
                    local tile=victim.getTile();
                    title=victim.getName(); victimID=victim.getID();
                    c.eq(S.soulSpeciesOfActor(victim),expected,"profile "+role);
                    c.ok(!S.canMarkEnemy(victim),"healthy rejected");
                    victim.setHitpoints(1);
                    S.hintSoulElite(victim);
                    local hint=victim.getSkills().getSkillByID("effects.pale_soul_elite");
                    c.ok(hint!=null && hint.getDescription().find(S.Souls[expected].Name)!=null,"target tooltip matches soul");
                    c.ok(S.canMarkEnemy(victim) && chain.onVerifyTarget(chief.getTile(),tile),"select at 1 HP");
                    c.ok(chain.onUse(chief,tile),"use chain");
                    c.ok(S.Battle.Mark!=null && S.Battle.Mark.Species==expected && S.Battle.Mark.Target==victimID,"correct marked actor");
                    if (fixed) c.ok(S.Battle.Mark.Champion,"legendary champion flag");
                    c.eq(S.countItems("misc.pale_chain"),chains,"no fee before infusion");
                    victim.kill(chief,null,::Const.FatalityType.None,true);
                    local corpse=N.getCorpse(tile);
                    c.ok(corpse!=null && "PaleSoul" in corpse && corpse.PaleSoul==victimID && corpse.IsHeadAttached,"intact marked remains");
                    if (fixed) c.ok(N.blocksResurrection(corpse) && N.raise(chief,tile)==null,"soul and resurrection gates independent");
                });
                T.finishCombatAndContinue(ts);
            },function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,340,function(_)
                {
                    T.caseRun(1002,"test_1002_victory_infusion",function(c)
                    {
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
