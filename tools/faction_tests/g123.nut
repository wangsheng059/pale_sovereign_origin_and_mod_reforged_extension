local mod = ::Hooks.register("z_tmp_cavalry_test_g123", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g123",{
        Title="Faction world 123", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local chief=S.chief(),pet=S.mainPet(), w=::World.Assets;
            S.set("IntroPending",0);world.setPause(true);
            local bro=S.createUndead("zombie",null,false), job=-1;
            foreach(i,j in S.CastleJobs) if (j.Key=="gem") job=i;
            T.caseRun(1231,"test_1231_eyes",function(c){
                c.ok(job>=0 && pet!=null,"gem job");
                local ini=pet.m.Attributes.Initiative,rd=pet.m.Attributes.RangedDefense;
                c.ok(S.forgeApply(job,pet,true),"gem pet");
                c.eq(pet.m.Attributes.Initiative,ini+6,"stored ini");
                c.eq(pet.m.Attributes.RangedDefense,rd+3,"stored def");
                c.ok(!S.forgeApply(job,pet,true),"once");
                local p=bro.getCurrentProperties(), raw=[p.Initiative,p.RangedDefense,p.Vision];
                c.ok(S.forgeApply(job,bro,false),"gem soldier");
                c.ok(!S.forgeApply(job,bro,false),"once soldier");
                local q=bro.getCurrentProperties();
                c.eq(q.Initiative,raw[0]+6,"ini");
                c.eq(q.RangedDefense,raw[1]+3,"rdef");
                c.eq(q.Vision,raw[2]+2,"sight");
                local skills=bro.getSkills();
                if (!skills.hasSkill("trait.pale_embalmed")) skills.add(::new("scripts/skills/traits/pale_undead_embalmed_trait"));
                skills.update();
                bro.setHitpoints(5);
                local max=bro.getHitpointsMax();
                S.repairUndead(true);
                c.approx(bro.getHitpoints(),5+max*0.36,1.0,"daily");
                bro.setHitpoints(5);
                ::BGP.heal(bro,40);
                c.eq(bro.getHitpoints(),51,"+15% heal");
            });
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"GemCheck",[dummy],function(ts){
                T.caseRun(1232,"test_1232_unleash",function(c){
                    local ar=T.prepareFlatArena(14,9),x=ar.X+3,y=ar.Y+3;
                    T.placeAt(chief,x,y);
                    local dst=::Tactical.getTileSquare(x+1,y);
                    if (!dst.IsEmpty) T.clearTile(dst);
                    local skill=chief.getSkills().getSkillByID("actives.unleash_companion");
                    c.ok(skill!=null,"has coffin");
                    if (!S.isDeployed(pet)) skill.onUse(chief,dst);
                    local a=dst.getEntity(), sks=a.getSkills(), gem=sks.getSkillByID("trait.pale_gem_eyes");
                    c.ok(gem!=null && gem.m.PalePetMode,"gem applied");
                    local p=clone a.getCurrentProperties(), raw=[p.Initiative,p.RangedDefense,p.Vision];
                    gem.onUpdate(p);
                    c.eq(p.Initiative,raw[0],"no repeat");
                    c.eq(p.RangedDefense,raw[1],"no repeat def");
                    c.eq(p.Vision,raw[2]+2,"only sight");
                    S.applyJadePet(pet,a);
                    c.eq(sks.getSkillsByFunction(@(s) s.getID()=="trait.pale_gem_eyes").len(),1,"idempotent");
                });
                T.finishCombatAndContinue(ts);
            },function(){ done(); });

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
