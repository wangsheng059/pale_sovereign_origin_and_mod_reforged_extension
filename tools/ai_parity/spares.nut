// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63spares", "1.0.0", "AI parity: weapon switches");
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
    local emit=null;
    local function dump(c,name,a)
    {
        local wire=PF.serializePublicLiveJsonStr(a,a.getAIAgent(),false,63);
        c.ok(wire!=null && wire.len()>0,name+" produced an offline board");
        if (wire==null) return;
        emit(name,wire);
    }
    emit=function(name,wire)
    {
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
    };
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
    T.registerGroup(mod, "g63spares", {
        Title = "AI parity: weapon switches",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 14,
        ArenaH = 12,
        OnTactical = function( _ts, _arena, _done )
        {
            local x = _arena.X + 4, y = _arena.Y + 3, c = T.newChecker();
            local AI = M.AI, A = S.Flight;
            local function up(u)
            {
                A.enterAirborne(u, {Instant=true, IsTakeOff=false, CooldownTurns=0, Reason="test"});
                c.ok(A.isAirborne(u), "airborne in the mounted duel");
                u.setActionPoints(9);
                u.setFatigue(0);
            }
            foreach (mode in ["broken", "flying", "ground", "return"])
            {
                local quick = mode != "broken", air = mode == "flying", back = mode == "return";
                local held = back ? "arming_sword" : "pale_heavy_lance";
                local spare = back ? "pale_heavy_lance" : "arming_sword";
                local mount = air ? "vampiric_bat_mount" : "knight_warhorse";
                AI.LanceSwitchRound = {};
                local u = T.spawnUnit("scripts/entity/tactical/player", player, x, y);
                u.setStartValuesEx(["sellsword_background"],false);
                T.equipLoadout(u,"scripts/items/weapons/"+held,"scripts/items/shields/wooden_shield","scripts/items/armor/linen_tunic",null);
                T.givePerk(u, "scripts/skills/perks/perk_pale_mounted_combat");
                if (quick) T.givePerk(u,"scripts/skills/perks/perk_quick_hands");
                local item = ::new("scripts/items/weapons/" + spare);
                u.getItems().addToBag(item);
                M.attach(u, M.newRecord(mount,{SkipTraits=true,Traits=""}));
                ready(u,true);
                local foe = T.spawnUnit("scripts/entity/tactical/humans/barbarian_chosen",enemy,x,y+(back?3:1));
                T.equipLoadout(foe,"scripts/items/weapons/arming_sword");
                if (air) M.attach(foe,M.newRecord(mount,{SkipTraits=true,Traits=""}),{Unit="",IsEnemyMount=true});
                ready(foe);
                if (air) { up(foe); up(u); }
                if (!quick) u.getMainhandItem().setCondition(0.0);
                u.getSkills().update();
                u.setActionPoints(9);
                local plan = AI.evaluateLanceSwitch(null,u,AI.getRoleProfile(u),[foe],null);
                c.ok(plan != null && plan.SwapItem == item, mode + " chooses its actual spare");
                dump(c,mode+"_pre",u);
                if (plan!=null)
                {
                    local swapper = ::new(AI.BehaviorScript);
                    swapper.m.Mode=plan.Mode;
                    swapper.m.Key=plan.Key;
                    swapper.m.Phase="swap";
                    swapper.m.SwapItem=plan.SwapItem;
                    swapper.m.TargetTile=plan.TargetTile;
                    swapper.onExecute(u);
                    c.eq(u.getActionPoints(),quick ? 9 : 5,mode+" item cost paid once");
                    c.eq(M.isLance(u.getMainhandItem()),back,mode+" hand changed");
                    local sid=back ? "actives.pale_lance_thrust" : "actives.slash";
                    local sk=u.getSkills().getSkillByID(sid);
                    c.ok(sk!=null,mode+" attack belongs to current hand");
                    c.ok(AI.evaluateLanceSwitch(null,u,AI.getRoleProfile(u),[foe],null)==null,mode+" no second switch");
                    if (sk!=null) T.logPair(mode,{hand=u.getMainhandItem().ClassName,ap=u.getActionPoints(),fat=u.getFatigue(),
                        skill=sid,price=sk.getActionPointCost(),skillFat=sk.getFatigueCost(),charge=M.getChargeBlock(u)==null});
                    dump(c,mode+"_post",u);
                }
                T.despawnUnit(foe);
                u.cancelAIControl();
                T.despawnUnit(u);
            }
            T.finishCase(651,"lance_and_spare",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
