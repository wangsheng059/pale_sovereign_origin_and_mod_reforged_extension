// Necromancy Grandmaster pulse: 8 hit points and 5 fatigue, once per round. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g212", "1.0.0", "Necromancy pulse");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign;
    T.registerGroup(mod,"g212",{
        Title="Necromancy pulse",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_212",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), x=ar.X+2, y=ar.Y+4, pets=::Const.Faction.PlayerAnimals;
                local owner=S.chief();
                T.placeAt(owner,x,y);
                local make=function(f,dx,dy)
                {
                    local a=T.spawnUnit("scripts/entity/tactical/enemies/skeleton_medium",f,x+dx,y+dy,false);
                    a.getFlags().set("undead",true);
                    a.setHitpoints(20);a.setFatigue(30);
                    return a;
                };
                T.caseRun(2120,"pulse_heals_and_rests",function(c)
                {
                    local near=make(pets,2,0), far=make(pets,7,0), foe=make(::Const.Faction.Enemy,0,2), fresh=make(pets,1,1);
                    fresh.setFatigue(3);fresh.setHitpoints(fresh.getHitpointsMax()-2);
                    local skill=near.getCurrentProperties().getMeleeSkill(), shot=near.getCurrentProperties().getRangedSkill();
                    local s=owner.getSkills();
                    if (!s.hasSkill("perk.bgp_necro_grandmaster")) s.add(::new("scripts/skills/perks/perk_bgp_necro_grandmaster"));
                    local perk=s.getSkillByID("perk.bgp_necro_grandmaster"), spell={ getID=@() "actives.bgp_necro_raise" };
                    perk.m.LastPulseRound=-1;
                    perk.onAnySkillExecuted(spell,near.getTile(),near,false);
                    c.eq(near.getHitpoints(),28,"heal 8");
                    c.eq(near.getFatigue(),25,"rest 5");
                    c.ok(near.getCurrentProperties().getMeleeSkill()==skill && near.getCurrentProperties().getRangedSkill()==shot,"no combat bonus");
                    c.ok(!near.getSkills().hasSkill("effects.bgp_necro_surge"),"old effect gone");
                    c.ok(far.getHitpoints()==20 && far.getFatigue()==30,"out of range "+owner.getTile().getDistanceTo(far.getTile()));
                    c.ok(foe.getHitpoints()==20 && foe.getFatigue()==30,"enemy undead");
                    c.ok(fresh.getFatigue()==0 && fresh.getHitpoints()==fresh.getHitpointsMax(),"clamped");
                    perk.onAnySkillExecuted(spell,near.getTile(),near,false);
                    c.ok(near.getHitpoints()==28 && near.getFatigue()==25,"once per round");
                    perk.m.LastPulseRound=-1;
                    perk.onAnySkillExecuted({ getID=@() "actives.slash" },near.getTile(),near,false);
                    c.eq(near.getFatigue(),25,"other skills do nothing");
                    local text=perk.getDescription();
                    c.ok(text.find("点疲劳")!=null && text.find("近战技能与远程技能至本轮结束")==null,"perk text");
                    T.logPair("pulse",{hp=near.getHitpoints(),fatigue=near.getFatigue(),melee=skill});
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
