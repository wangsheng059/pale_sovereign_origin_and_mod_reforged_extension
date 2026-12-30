// Lethal reaction during takeoff. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g201", "1.0.0", "Lethal reaction during takeoff");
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
    T.registerGroup(mod,"g201",{
        Title="Lethal reaction during takeoff",Kind="tactical",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=14,ArenaH=12,Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), step=null, i=0, kills=0, fly=S.Flight;
            local center=::Tactical.getTileSquare(ar.X+5,ar.Y+5), next=center.getNextTile(2);
            local cases=[["rf_draugr_shaman","bone_eagle"],["goblin_shaman","sky_hunter_bat"],
                ["orc_shaman","wyvern_tamed"],["rf_draugr_shaman","undead_eagle"]];
            step=function()
            {
                if (i==cases.len())
                {
                    c.ok(kills>=2,"several lethal reactions confirmed");
                    T.finishCase(2010,"mounted_death_after_takeoff",c);done();return;
                }
                local row=cases[i++], name=row[0], mount=row[1], a=null, t=null;
                try
                {
                    a=T.spawnUnit(root+"enemies/"+name,enemy,center.SquareCoords.X,center.SquareCoords.Y);
                    t=T.spawnUnit(root+"enemies/bandit_raider",pet,next.SquareCoords.X,next.SquareCoords.Y);
                    T.equipLoadout(a,"scripts/items/weapons/wooden_stick",null,null,null);
                    T.equipLoadout(t,"scripts/items/weapons/fighting_spear",null,null,null);
                    M.attach(a,M.newRecord(mount,{SkipTraits=true}));
                    fly.grantFlightSkills(a);
                    a.getSkills().onCombatStarted();t.getSkills().onCombatStarted();
                    if (fly.isAirborne(a)) fly.landActor(a,"test",null,0);
                    local st=fly.ensureState(a);st.StanceCooldownUntil=0;
                    a.getBaseProperties().MeleeDefense=-40;
                    t.getBaseProperties().MeleeSkill=180;
                    a.getSkills().removeByID("perk.nine_lives");
                    a.getSkills().update();t.getSkills().update();
                    a.setHitpoints(1);a.setActionPoints(10);a.setFatigue(0);
                    t.setHitpoints(t.getHitpointsMax());t.setActionPoints(9);t.setFatigue(0);
                    T.lightArena();T.ensureVisible(a,next);T.ensureVisible(t,center);
                    local sk=a.getSkills().getSkillByID(fly.TakeOffID),block=fly.getTakeOffBlock(a);
                    c.ok(block==null && sk!=null && sk.isUsable() && sk.isAffordable(),mount+" takeoff ready "+block);
                    c.ok(t.hasZoneOfControl() && t.getSkills().getAttackOfOpportunity()!=null,mount+" reaction available");
                    local start=fly.ownsMapTile(a), used=sk.use(center);
                    if(!T.isOnField(a))
                    {
                        ++kills;
                        c.ok(!fly.ownsMapTile(a),mount+" no sprite access after death");
                        if(a!=null && !::MSU.isNull(a)) a.setDirty(true);
                    }
                    c.ok(start,mount+" live tile owner at start");
                    T.logPair(mount,{victim=name,alive=T.isOnField(a)?1:0,used=used?1:0});
                }
                catch(err){c.ok(false,mount+" "+err);::logInfo("[CAV_TEST][CASE_ERROR] "+mount+" "+err);}
                T.waitUntilIdle(function()
                {
                    foreach(u in [a,t]) if (T.isOnField(u))T.despawnUnit(u);
                    T.clearTile(center);T.clearTile(next);
                    T.waitUntilIdle(step,120);
                },250);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
