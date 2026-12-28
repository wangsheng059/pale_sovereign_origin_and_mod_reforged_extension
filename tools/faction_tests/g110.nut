local mod = ::Hooks.register("z_tmp_cavalry_test_g110", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g110",{
        Title="Faction world 110", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local chief=S.chief(),pet=S.mainPet(),w=::World.Assets,co=M.Coffins,bench=null;
            S.set("IntroPending",0); world.setPause(true);
            local r=M.newRecord("warhorse",{Traits="horse_draft_blood,living_skittish",Victories=14});
            M.updateBoundRecord(chief,r);
            foreach (b in ::World.getPlayerRoster().getAll()) if (b.getID()!=chief.getID() && !b.getFlags().has("undead")) {bench=b;break;}
            if (bench!=null) M.updateBoundRecord(bench,M.newRecord("warhorse",{Traits="living_nimble",Victories=14,Rides=false}));
            S.promoteGuard(pet);
            w.getStash().add(::new("scripts/items/loot/ancient_gold_coins_item"));
            local z=co.claimLichSteed(pet,"ancient_gold_coins",false);
            local data=co.readData(pet), old=M.unpack(data.LichRec);
            old.Victories=14;old.Traits="horse_draft_blood";
            old.DurMax=M.getMaxDurability(old);old.Dur=old.DurMax;
            data.LichRec=M.pack(old);co.writeData(pet,data);
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"Veteran",[dummy],function(ts){
                T.caseRun(1101,"test_1101_riding",function(c){
                    c.ok(M.isMounted(chief) && M.getState(chief).Record.UID==r.UID,"real rider");
                    local ar=T.prepareFlatArena(14,9), x=ar.X+3,y=ar.Y+2;
                    T.placeAt(chief,x,y);
                    local dst=::Tactical.getTileSquare(x+1,y);
                    if (!dst.IsEmpty) T.clearTile(dst);
                    local skill=chief.getSkills().getSkillByID("actives.unleash_companion");
                    c.ok(z.OK && skill!=null,"steed");
                    if (!S.isDeployed(pet)) skill.onUse(chief,dst);
                    c.ok(dst.IsOccupiedByActor && M.isMounted(dst.getEntity()),"deployed");
                    local st=M.getState(dst.getEntity());
                    c.ok(st.Record.UID==old.UID && st.Record.Victories==14 && "IsCoffinPet" in st,"correct steed and progress");
                    local shadow=M.newRecord("warhorse",{Victories=14,Traits="living_skittish"});
                    local fake=M.newState(shadow);fake.Dismounted=true;
                    local entry={Side="ours",State=fake,Record=shadow,InBattle=true,RiderDead=false};
                    c.ok(!M.creditMountVictory(entry,chief,{Result="kept"}) && shadow.Victories==14,"dismount disqualifies");
                });
                T.finishCombatAndContinue(ts);
            },function(){
                ::Time.scheduleEvent(::TimeUnit.Real,450,function(_){
                    T.caseRun(1102,"test_1102_both_veterans",function(c){
                        local live=M.getBoundRecord(chief), mount=M.unpack(co.readData(pet).LichRec);
                        c.eq(live.Victories,15,"rider victory");
                        c.eq(mount.Victories,15,"pet victory");
                        c.eq(live.Traits,"horse_draft_blood,acq_veteran","replaces skittish");
                        c.eq(mount.Traits,"horse_draft_blood,acq_veteran","coffin veteran");
                        c.ok(!live.Trained && !mount.Trained,"training unused");
                        c.ok(mount.Dur==mount.DurMax && mount.DurMax==M.getMaxDurability(mount),"scaled without damage");
                        if (bench!=null) c.eq(M.getBoundRecord(bench).Victories,14,"on foot");
                        T.logPair("veterans",{rider=live.Victories,coffin=mount.Victories,raw=mount.DurMax,scaled=co.getScaledDurability(mount).DurMax});
                    });
                    done();
                },null);
            });

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
