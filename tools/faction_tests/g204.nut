// Guard promotion and real mount transitions. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g204", "1.0.0", "Guard promotion and real mount transitions");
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
    T.registerGroup(mod,"g204",{
        Title="Guard promotion and real mount transitions", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=14,ArenaH=12,Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local oldChief=S.chief, oldOath=S.oath;
            T.caseRun(2040,"guard_roles_on_foot_and_horse",function(c)
            {
                S.beginBattle(false);M.Battle=M.newBattle();
                local chief=T.spawnUnit(root+"player",player,ar.X+3,ar.Y+4);
                chief.setStartValuesEx(["pale_necromancer_background"],false);
                chief.getFlags().set("PaleChief",true);
                S.chief=@() chief;S.oath=@() S.Oath.Champion;
                local bag=chief.getItems(), slot=::Const.ItemSlot.Accessory, old=bag.getItemAtSlot(slot);
                if (old!=null && old!=-1) bag.unequip(old);
                local G=S.GuardAI, unit=null;
                local function equip(it)
                {
                    bag.equip(it);chief.getSkills().update();
                    unit=T.spawnUnit(NP.TypeDefs[it.getType()].Pet,pet,ar.X+4,ar.Y+4);
                    unit.m.IsControlledByPlayer=false;
                    unit.setItem(it);it.setEntity(unit);unit.applyCompanionScaling();
                    unit.getSkills().onCombatStarted();unit.getSkills().update();
                    unit.setHitpoints(unit.getHitpointsMax());unit.setActionPoints(unit.getActionPointsMax());unit.setFatigue(0);
                    T.lightArena();T.ensureVisible(unit,unit.getTile());
                    local ag=unit.getAIAgent(); AI.ensureAgentBehavior(ag,true);ag.onTurnStarted();
                    return ag;
                }
                local guard=S.makeGuard(true);guard.m.Wounds=0;
                c.eq(G.arrival(guard),"guard","origin guard before promotion");
                local ag=equip(guard);
                c.ok(!AI.isLichKing(unit) && !AI.getRoleProfile(unit).IsLichKing && G.stage(unit)=="guard","basic guard is not a king");
                c.ok(!AI.isLichKing(chief),"chief is not the guard");
                guard.setEntity(null);T.despawnUnit(unit);bag.unequip(guard);
                S.promoteGuard(guard);guard.m.Wounds=0;
                c.eq(G.arrival(guard),"foot","no steed yet");
                local d=M.Coffins.readData(guard);
                local rec=M.newRecord("bone_warhorse",{Source="lich_steed",Locked=true,FactoryGiven=true,ArmorLocked=false,Rides=true,SkipTraits=true});
                d.Mode="lich";d.LichRec=M.pack(rec);d.BrokenLock=true;d.Rides=true;
                M.Coffins.writeData(guard,d);
                c.eq(G.arrival(guard),"foot","broken mount cannot deploy");
                d.BrokenLock=false;d.Rides=false;M.Coffins.writeData(guard,d);
                c.eq(G.arrival(guard),"foot","stabled horse");
                d.Rides=true;M.Coffins.writeData(guard,d);
                c.eq(G.arrival(guard),"rider","mounted release");
                local key=M.Coffins.getCoffinKey(guard);
                M.Coffins.BattleStates[key] <- {Dismounted=true,Destroyed=false,Dur=10};
                c.eq(G.arrival(guard),"foot","same battle re-release after a dismount");
                delete M.Coffins.BattleStates[key];
                ag=equip(guard);
                c.ok(M.isMounted(unit) && AI.getRoleProfile(unit).IsLichKing && G.stage(unit)=="rider","mounted king");
                S.applyLichSkills(unit,chief);
                c.ok(chief.getSkills().hasSkill("effects.pale_lich_ward") && !AI.isLichKing(chief),"ward does not change role");
                local form=ag.getBehavior(ids.PaleFormation);
                c.ok(form!=null,"formation attached");
                local mounted=ag.getBehavior(ids.PaleMountedCharge);
                c.ok(mounted!=null,"cavalry attached");
                if (form!=null)
                {
                    form.onEvaluate(unit);
                    c.eq(form.m.LastStage,"rider","formation reads live mount");
                    form.m.Joined=true;form.m.VisitedTiles["stale"] <- true;form.m.BlockedRound=::Time.getRound();
                }
                M.detach(unit);unit.getSkills().update();
                c.ok(!M.isMounted(unit) && AI.isLichKing(unit) && G.stage(unit)=="foot","lost mount while item still says rider");
                if (form!=null)
                {
                    form.onEvaluate(unit);
                    c.ok(form.m.LastStage=="foot" && form.m.BlockedRound==-1 && !("stale" in form.m.VisitedTiles),"release old movement state");
                }
                M.attach(unit,rec);unit.getSkills().update();
                c.eq(G.stage(unit),"rider","remounted without a new actor");
                local oldAP=unit.getActionPoints(), tile=chief.getTile(), rot=::new("scripts/ai/pale_champion_rotation");
                rot.m.TargetTile=tile;rot.m.TargetID=unit.getID();rot.m.Skill=unit.getSkills().getSkillByID("actives.rotation");
                c.ok(rot.m.Skill!=null,"rotation available");
                rot.onExecute(unit);
                c.ok(unit.getActionPoints()==oldAP && chief.getTile().ID==tile.ID,"stale rotation not paid");
                c.ok(::doesBrushExist("fh_unit_skeleton_boss_head_dead_bloodpool") || ::doesBrushExist("bust_head_dead_bloodpool"),"available head effect");
                T.logPair("guard_changes",{onFoot=1,rider=1,swapped=0,actor=unit.getID()});
            });
            S.chief=oldChief;S.oath=oldOath;done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
