// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63pricing", "1.0.0", "AI parity: pricing");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;

    T.registerGroup(mod, "g63pricing", {
        Title = "AI parity: pricing",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local c=T.newChecker(), E=::Elemental, PF=::BGP.Autopilot.Frontline;
            local x=_arena.X+2, y=_arena.Y+3;
            local a=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",::Const.Faction.Player,x,y);
            local t=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",::Const.Faction.Enemy,x,y+1);
            T.equipLoadout(a,"scripts/items/weapons/arming_sword");
            local weapon=a.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            c.ok(E.temper(weapon,"Fire",8,8),"fixed weapon channel");
            local sk=a.getSkills().getSkillByID("actives.slash");
            local hp=t.getHitpoints(), body=::Const.BodyPart.Body;
            local function measure(name)
            {
                local x=E.preview(a,t,sk,10.0,0.0,t.getArmor(body),40.0);
                local v=PF.computeSkillExpectedDamage(a,sk,t);
                T.logPair(name,{hp=x.HP,wear=x.Wear,mount=x.Mount,extra=x.Extra,score=v.OnHitVal,hit=v.HitF,raw=v.OnHitRawHP});
                return x;
            }
            local first=measure("plain");
            local burn=E.counter(t,E.Status[2],E.StatusNames[2],2);
            burn.m.Layers.push(2);burn.m.Layers.push(2);
            local before=measure("burst");
            local friend=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",::Const.Faction.Player,x,y+2);
            local after=measure("burst_ally");
            c.ok(t.getHitpoints()==hp && burn.m.Layers.len()==2,"preview is read only");
            T.despawnUnit(friend);
            local rec=M.newRecord("war_mammoth",{SkipTraits=true,Armor="mammoth_iron_spiked_barding",ArmorVal=165});
            M.attach(t,rec,{Unit="",IsEnemyMount=true});
            local state=M.getState(t);
            c.ok(state!=null && state.Riding,"mounted target");
            local dur=state.Record.Dur,saddle=state.Record.ArmorVal;
            measure("mounted");
            c.ok(state.Record.Dur==dur && state.Record.ArmorVal==saddle,"preview leaves rider and mount intact");
            M.detach(t);
            local cost=sk.getFatigueCost(), move={AP=0,Fat=0,Tiles=0}, ap=sk.getActionPointCost()*2;
            local normal=PF.rolloutSwings(a,sk,move,ap,cost*2,4);
            local shocked=E.counter(a,E.Status[4],E.StatusNames[4],4);
            shocked.m.Layers.push(2);
            local tight=PF.rolloutSwings(a,sk,move,ap,cost*2,4);
            local enough=PF.rolloutSwings(a,sk,move,ap,cost*2+2,4);
            T.logPair("fatigue",{cost=cost,ap=ap,normal=normal,tight=tight,enough=enough});
            c.ok(cost>0 && normal==2 && enough==2,"two attacks when affordable");
            c.ok(after.Extra<before.Extra,"friendly burst damage reduces the attack value");
            c.eq(first.HP,before.HP,"a potential burst does not inflate the direct hit");
            c.eq(tight,1,"shock prevents the second tight attack");
            c.eq(PF.rolloutSwings(a,sk,move,ap,cost,4),1,"shock cannot veto the first affordable attack");
            T.despawnUnit(a);T.despawnUnit(t);
            T.finishCase(635,"plan_a_pricing",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
