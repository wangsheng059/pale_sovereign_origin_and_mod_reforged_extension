// Mounted spellcasters and cavalry controls. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g198", "1.0.0", "Mounted spellcasters and cavalry controls");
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
    T.registerGroup(mod,"g198",{
        Title="Mounted spellcasters and cavalry controls",Kind="tactical",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=16,ArenaH=14,Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), fly=S.Flight, i=0, step=null;
            local rows=[
                ["orc_shaman","war_boar","orc"],["orc_shaman","wyvern_tamed","orc"],
                ["goblin_shaman","dire_mount_wolf","goblin"],["goblin_shaman","cave_bat","goblin"],
                ["goblin_arch_shaman_boss","sky_hunter_bat","goblin"],
                ["rf_draugr_shaman","bone_eagle","barrow"],["skeleton_priest","bone_warhorse","undead"],
                ["orc_ironscar_ravager","war_boar",null],["orc_warrior","war_boar",null],
                ["skeleton_heavy","bone_warhorse",null],["rf_vampire_lord","bone_warhorse",null]
            ];
            step=function()
            {
                if (i==rows.len()){T.finishCase(1980,"casters_and_melee_riders",c);done();return;}
                local row=rows[i++], name=row[0], mount=row[1], label=name+"_"+mount, units=[];
                local spawn=function(id,side,x,y)
                {
                    local u=T.spawnUnit(root+"enemies/"+id,side,ar.X+x,ar.Y+y);
                    units.push(u);u.assignRandomEquipment();u.onSpawned();u.getSkills().update();
                    u.setHitpoints(u.getHitpointsMax());u.setActionPoints(u.getActionPointsMax());u.setFatigue(0);
                    return u;
                };
                try
                {
                    local a=spawn(name,enemy,4,6);
                    if (M.isMounted(a)) M.detach(a);
                    c.ok(AI.getRoleProfile(a).Caster==null,label+" on foot");
                    M.attach(a,M.newRecord(mount,{SkipTraits=true}));
                    a.getSkills().onCombatStarted();
                    if (fly.isFlyingRider(a))
                    {
                        fly.grantFlightSkills(a);
                        fly.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                    }
                    a.getSkills().update();a.setActionPoints(a.getActionPointsMax());a.setFatigue(0);
                    local role=AI.getRoleProfile(a);
                    c.ok(role.IsMounted && role.Caster==row[2],label+" correct mounted role "+role.Caster);
                    local ally=spawn("orc_warrior",enemy,5,7);
                    local foes=[spawn("bandit_raider",pet,8,6),spawn("bandit_raider",pet,9,6)];
                    local ag=a.getAIAgent();AI.ensureAgentBehavior(ag,true);ag.onTurnStarted();T.lightArena();
                    local known=ag.getKnownOpponents();known.clear();
                    foreach(u in foes)
                    {
                        T.ensureVisible(a,u.getTile());
                        known.push({Actor=::MSU.asWeakTableRef(u),Tile=u.getTile(),TTL=6});
                    }
                    local b=ag.getBehavior(ids.PaleMountedCharge), pick=AI.evaluateActor(b,a,{});
                    local mode=pick==null?"-":pick.Mode, id=pick==null || pick.SkillID==null?"-":pick.SkillID;
                    if (role.Caster!=null)
                    {
                        c.ok(mode!="charge" && mode!="move_charge" && mode!="spectral_charge",label+" no blind charge");
                        c.ok(id!="move_stage_charge" && id!="wait_for_charge",label+" no staging");
                        local target=foes[0];
                        local plan={Target=target,Landing=target.getTile(),Hazard=0};
                        local odds={RamKills=false,LethalChance=0.2,BraceInfo={CanBrace=false}};
                        AI.openCache(b,a,foes);
                        local reckless=AI.Casters.acceptCharge(a,plan,odds,1);
                        odds.RamKills=true;odds.LethalChance=1.0;
                        local crowd=AI.Casters.acceptCharge(a,plan,odds,2);
                        AI.closeCache();
                        T.despawnUnit(foes[1]);
                        known.clear();
                        known.push({Actor=::MSU.asWeakTableRef(target),Tile=target.getTile(),TTL=6});
                        T.lightArena();T.ensureVisible(a,target.getTile());
                        AI.openCache(b,a,[target]);
                        local finish=AI.Casters.acceptCharge(a,plan,odds,1);
                        odds.BraceInfo.CanBrace=true;
                        local brace=AI.Casters.acceptCharge(a,plan,odds,1);
                        AI.closeCache();
                        c.ok(!reckless && !crowd && finish && !brace,label+" lethal isolated target only "+reckless+"/"+crowd+"/"+finish+"/"+brace);
                    }
                    T.logPair(label,{school=role.Caster==null?"-":role.Caster,mode=mode,skill=id,air=fly.isAirborne(a)?1:0});
                    M.detach(a);
                    c.ok(AI.getRoleProfile(a).Caster==null,label+" no stale role after dismount");
                }catch(err)
                {
                    AI.closeCache();
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+label+" "+err);
                    c.ok(false,label+" "+err);
                }
                foreach(u in units)if(T.isOnField(u))T.despawnUnit(u);
                T.waitUntilIdle(step,150);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
