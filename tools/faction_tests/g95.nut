local mod = ::Hooks.register("z_tmp_cavalry_test_g95", "1.0.0", "Faction combat 95");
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
    T.registerGroup(mod,"g95",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = "FH" in S ? S.FH : null, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_95",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local N=::BGP.Necro, hc=::HumanSlaveCapture, stash=::World.Assets.getStash();
                local owner=spawn("player",pc,0,1);
                owner.setStartValuesEx(["bgp_necromancer_background"],false);
                if (!N.canRaiseAll(owner)) owner.getSkills().add(::new("scripts/skills/backgrounds/bgp_necromancer_background"));
                local slot=::Const.ItemSlot.Accessory, old=owner.getItems().getItemAtSlot(slot);
                if (old!=null) owner.getItems().unequip(old);
                local bind=owner.getSkills().getSkillByID("actives.bgp_necro_bind");
                if (bind==null)
                {
                    bind=::new("scripts/skills/actives/bgp_necro_bind_skill");
                    owner.getSkills().add(bind);
                }
                local orig=hc.getCfg;
                hc.getCfg=function(id,dflt) { return id=="NetCaptureChance"?100:id=="CaptureChance"?0:orig.call(this,id,dflt); };
                local count=function()
                {
                    local n=0;
                    foreach (it in stash.getItems()) if (it!=null && it.getID()=="misc.hsc_captive") ++n;
                    return n;
                };
                local before=count(), tile=null, firstID=0, row=null, raised=null, raisedPending=-1;
                T.caseRun(951,"test_951_two_netted_kings",function(c)
                {
                    c.eq(hc.Pending.len(),0,"new encounter");
                    foreach (i in [0,1])
                    {
                        local u=spawn("humans/barbarian_chosen",enemy,1+i,1);
                        u.getSkills().add(::new("scripts/skills/effects/net_effect"));
                        local id=u.getID();
                        if (i==0) { tile=u.getTile(); firstID=id; }
                        u.kill(owner,null,::Const.FatalityType.None,true);
                        c.eq(hc.Pending.len(),i+1,"net captured victim "+id);
                    }
                    if (hc.Pending.len()!=2) return;
                    row=hc.Pending[1];
                    c.ok(hc.Pending[0].Netted && row.Netted && row.ClassName=="barbarian_chosen","two copies of the same enemy type");
                    local corpse=N.getCorpse(tile);
                    c.ok(corpse!=null && N.getRaisePlan(owner,corpse)!=null,"real corpse can rise");
                    local preview=M.Raise.previewRaise(owner,tile);
                    c.ok(preview.Valid && hc.Pending.len()==2,"preview cannot consume");
                    raised=N.raise(owner,tile);
                    c.ok(raised!=null && raised.isAlive(),"raise the first king");
                    raisedPending=hc.Pending.len();
                    c.ok(raisedPending==1 && hc.Pending[0]==row,"only second king remains in capture queue");
                });
                hc.getCfg=orig;
                ::Time.scheduleEvent(::TimeUnit.Real,1200,function(_)
                {
                    T.caseRun(952,"test_952_bind_then_flush",function(c)
                    {
                        if (raised==null) { c.ok(false,"corpse did not rise"); return; }
                        c.ok(bind.canCommand(owner,raised),"caster owns minion");
                        local success=bind.onUse(owner,tile), it=owner.getItems().getItemAtSlot(slot);
                        local bound=it!=null && S.isCoffin(it);
                        c.ok(success && bound,"real bind succeeds");
                        c.ok(!bind.onUse(owner,tile),"second bind is not a second reward");
                        hc.onBattleEnded(true);
                        local n=count()-before;
                        c.eq(n,1,"only other victim enters stash");
                        hc.onBattleEnded(true);
                        c.eq(count()-before,n,"flushing again is idempotent");
                        c.eq(hc.Pending.len(),0,"no stale candidates");
                        T.logPair("net_raise_bind",{actor=firstID,attempts=2,afterRaise=raisedPending,coffin=bound?1:0,captives=n});
                    });
                    T.waitUntilIdle(function()
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                    });
                },null);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
