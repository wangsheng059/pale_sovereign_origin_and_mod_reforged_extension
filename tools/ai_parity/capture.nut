// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63capture", "1.0.0", "AI parity: capture");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    /*OFFLINE_SERIALIZERS*/
    local PF=::BGP.Autopilot.Frontline, E=::Elemental, enemy=::Const.Faction.Enemy, player=::Const.Faction.Player;
    local function dump(c,name,a)
    {
        local wire=PF.serializePublicLiveJsonStr(a,a.getAIAgent(),false,63);
        c.ok(wire!=null && wire.len()>0,name+" produced an offline board");
        if (wire==null) return;
        local chunk="", index=0;
        for (local i=0;i<wire.len();++i)
        {
            local ch=wire.slice(i,i+1);
            chunk += ch==" " ? "%20" : ch=="%" ? "%25" : ch;
            if (chunk.len()>=350 || i+1==wire.len())
            {
                T.logPair(name,{seq=index++,wire=chunk});
                chunk="";
            }
        }
    }
    local function ready(u,hero=false)
    {
        u.getSkills().onCombatStarted();
        u.getSkills().update();
        u.setHitpoints(u.getHitpointsMax());
        u.setActionPoints(u.getActionPointsMax());
        u.setFatigue(0);
        if (hero)
        {
            u.m.IsControlledByPlayer=true;
            u.enableAIControl();
        }
        local ag=u.getAIAgent();
        if (ag!=null) { M.AI.ensureAgentBehavior(ag,true); ag.onTurnStarted(); }
    }
    T.registerGroup(mod, "g63capture", {
        Title = "AI parity: capture",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local x=_arena.X+2, y=_arena.Y+3, c=T.newChecker(), units=[];
            local hero=T.spawnUnit("scripts/entity/tactical/player",player,x,y);
            units.push(hero);
            hero.setStartValuesEx(["sellsword_background"],false);
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
            local weapon=hero.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            E.temper(weapon,"Fire",6,10);
            hero.getSkills().add(::new("scripts/skills/perks/perk_elem_empower"));
            ready(hero,true);
            foreach (i,id in ["wild_rock_unhold","orc_bone_flayer","orc_shaman"])
            {
                local u=T.spawnUnit("scripts/entity/tactical/enemies/"+id,enemy,x+1+i,y+i);
                units.push(u);
                S.FH.frontAttributes(u,id);
                if (i!=0) S.FH.frontEquipment(u,id,i==1?"dual":"");
                ready(u);
            }
            dump(c,"base",hero);
            hero.cancelAIControl();
            foreach (u in units) T.despawnUnit(u);
            T.finishCase(633,"offline_capture",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
