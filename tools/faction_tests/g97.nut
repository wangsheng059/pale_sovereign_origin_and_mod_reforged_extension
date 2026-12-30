local mod = ::Hooks.register("z_tmp_cavalry_test_g97", "1.0.0", "Faction combat 97");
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
    T.registerGroup(mod,"g97",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_97",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local owner=spawn("player",pc,0,0), hc=::HumanSlaveCapture, pending=::AC.Claims, R=M.Raise, N=::BGP.Necro;
                owner.setStartValuesEx(["bgp_necromancer_background"],false);
                if (!N.canRaiseAll(owner)) owner.getSkills().add(::new("scripts/skills/backgrounds/bgp_necromancer_background"));
                local oldCfg=hc.getCfg;
                hc.getCfg=function(id,dflt) { return id=="NetCaptureChance" || id=="CaptureChance"?100:oldCfg.call(this,id,dflt); };
                T.caseRun(971,"test_971_interrupted_raise_preserves_captive",function(c)
                {
                    local u=spawn("humans/noble_footman",enemy,1,0);
                    T.equipLoadout(u,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/linen_tunic",null);
                    local rider=M.newRecord("warhorse",{ SkipTraits = true,Dur=5});
                    M.putArmor(rider,M.newArmorRecord("mail_barding",{Val=50}));
                    M.attach(u,rider);
                    u.setHitpoints(10);
                    local tile=u.getTile(), id=u.getID();
                    u.onDamageReceived(owner,null,T.makePhysicalHit(80,0,1.0,::Const.BodyPart.Body));
                    c.ok(!u.isAlive() && hc.Pending.len()==1,"hostile rider registered");
                    local old=hc.Pending[0], body=N.getCorpse(tile), pre=R.previewRaise(owner,tile);
                    c.ok(pre.Valid && !pre.Mounted && old.ActorID==id,"pending mapped to corpse");
                    local last=R.DebugFailStage, result=null;
                    R.DebugFailStage="spawn";
                    try { result=N.raise(owner,tile); } catch (ex) { R.DebugFailStage=last; throw ex; }
                    R.DebugFailStage=last;
                    c.ok(result==null && body==N.getCorpse(tile) && hc.Pending.len()==1 && old==hc.Pending[0],"failed raise restores exact individual");
                    local newUnit=N.raise(owner,tile);
                    c.ok(newUnit!=null && M.getState(newUnit)==null && hc.Pending.len()==0,"committed raise removes reservation");
                    if (newUnit!=null) T.despawnUnit(newUnit);
                });
                T.caseRun(972,"test_972_claims_and_defeat",function(c)
                {
                    local stash=::World.Assets.getStash(), before=hc.countCaptives();
                    foreach (i,key in ["FH_NoCapture","FH_Boss","FH_PatrolBoss","FH_Contestant","FH_Summon","PaleCrusaderBoss"])
                    {
                        local u=spawn("humans/noble_footman",enemy,i+1,2);
                        u.getFlags().set(key,true);
                        c.ok(!hc.isCapturable(u,owner),"protected "+key);
                        u.kill(owner,null,::Const.FatalityType.None,true);
                    }
                    c.eq(hc.Pending.len(),0,"no protected units");
                    local food=spawn("humans/noble_footman",enemy,1,3), tile=food.getTile();
                    food.kill(owner,null,::Const.FatalityType.None,true);
                    c.eq(hc.Pending.len(),1,"single captive");
                    N.consumeCorpse(N.getCorpse(tile));
                    c.eq(hc.Pending.len(),0,"corpse spent on something else");
                    local pendingDeath=spawn("humans/noble_footman",enemy,3,3);
                    hc.onActorDeath(pendingDeath,owner);
                    pendingDeath.kill(owner,null,::Const.FatalityType.None,true);
                    c.eq(hc.Pending.len(),1,"two callbacks one capture");
                    hc.onBattleEnded(false);
                    hc.onBattleEnded(true);
                    c.eq(hc.Pending.len(),0,"defeat clears queue");
                    c.eq(hc.countCaptives(),before,"late victory cannot deliver");
                    c.ok(pending.Settled && pending.Report.Stored==0,"battle closed");
                    pending.reset();
                    c.ok(!pending.Settled && pending.Pending==hc.Pending && pending.Rows.len()==0,"fresh state");
                });
                hc.getCfg=oldCfg;
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
