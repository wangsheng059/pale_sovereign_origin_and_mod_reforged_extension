// Cross-module rules for the integrated Black Pyramid. Keep legacy IDs and flag names
// available to saved games, but keep ownership and champion setup private to this mod.
::LocalBlackPyramid <- {
    Mod = ::Hooks.register("mod_local_black_pyramid", "1.0.0", "黑色金字塔 · 合集兼容"),
    Champions = {},
    Pending = null,
    BossLimit = 2,
    BossDay = 100
};
local BP = ::LocalBlackPyramid;

BP.isPaleBrother <- function( actor )
{
    local flags = actor.getFlags();
    return flags.has("PaleChief") || flags.has("PalePermanentUndead");
};

BP.isOwned <- function( actor, troop = null )
{
    if (troop != null && (("PaleAlly" in troop && troop.PaleAlly)
        || ("PaleChampion" in troop && troop.PaleChampion)
        || ("PaleProfile" in troop && troop.PaleProfile != ""))) return true;
    local flags = actor.getFlags();
    if (flags.has("bgp_necro_minion") || flags.has("PaleRaised") || BP.isPaleBrother(actor)) return true;
    local cls = actor.ClassName;
    if (cls.find("bgp_undead_") == 0 || cls.find("bgp_pet_") == 0 || cls.find("companions_") == 0) return true;
    local faction = troop != null && "Faction" in troop ? troop.Faction : actor.getFaction();
    return faction == ::Const.Faction.Player || faction == ::Const.Faction.PlayerAnimals;
};

// This runs after makeMiniboss succeeds and before equipment is drawn. The
// wrapper still lets the engine own callbacks, loadouts, names and night effects.
BP.promote <- function( unit )
{
    local ctx = BP.Pending;
    if (ctx == null || ctx.Done || ctx.ID != unit.getID() || !unit.m.IsMiniboss) return;
    ctx.Done = true;
    if (BP.isOwned(unit, ctx.Troop)) return;
    local tm = ctx.Manager;
    if (ctx.Beast && !ctx.Scenario) ++tm.m.AC_BeastChampionCount;
    if (ctx.Key == null) return;
    if (!ctx.Scenario)
    {
        if (::World.getTime().Days < BP.BossDay || tm.m.BPChampionTotal >= BP.BossLimit) return;
        ++tm.m.BPChampionTotal;
    }
    BP.upgrade.call(tm, unit, ctx.Key);
};

BP.Mod.queue(function()
{
    BP.Mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
    {
        q.m.AC_BeastChampionCount <- 0;
        q.m.BPChampionTotal <- 0;

        q.setupEntity = @(__original) function( _e, _t )
        {
            if (_t.Variant == 0 || !::Const.DLC.Wildmen || !("Script" in _t))
                return __original(_e, _t);
            local key = _t.Script in BP.Champions ? BP.Champions[_t.Script] : null;
            local ac = "AC_PH_Compat" in ::getroottable() ? ::AC_PH_Compat : null;
            local beast = ac != null && "isBeastScript" in ac && ac.isBeastScript(_t.Script);
            if ((key == null && !beast) || BP.isOwned(_e, _t))
                return __original(_e, _t);
            local scenario = ::Tactical.State.isScenarioMode();
            local limit = ac != null && "MaxBeastChampionsPerBattle" in ac ? ac.MaxBeastChampionsPerBattle : BP.BossLimit;
            if (beast && !scenario && this.m.AC_BeastChampionCount >= limit)
            {
                // Keep the original world troop and its identity for death bookkeeping.
                local variant = _t.Variant, name = "Name" in _t ? _t.Name : null;
                _t.Variant = 0;
                if (name != null) _t.Name = "";
                local ret = null;
                try { ret = __original(_e, _t); }
                catch (error)
                {
                    _t.Variant = variant;
                    if (name != null) _t.Name = name;
                    throw error;
                }
                _t.Variant = variant;
                if (name != null) _t.Name = name;
                return ret;
            }
            local prev = BP.Pending, ret = null;
            BP.Pending = { ID = _e.getID(), Troop = _t, Key = key, Beast = beast,
                Scenario = scenario, Manager = this, Done = false };
            try
            {
                ret = __original(_e, _t);
                // Other beast classes and optional champion providers have no dedicated hook.
                BP.promote(_e);
            }
            catch (error)
            {
                BP.Pending = prev;
                throw error;
            }
            BP.Pending = prev;
            return ret;
        };
    });
    foreach (path in ["spider", "ghoul_high", "lindwurm", "serpent",
                      "black_pyramid_mummy", "black_pyramid_direwolf_champion"])
    {
        BP.Mod.hook("scripts/entity/tactical/enemies/" + path, function(q)
        {
            q.makeMiniboss = @(__original) function()
            {
                local ret = __original();
                if (BP.Pending != null) BP.promote(this);
                return ret;
            };
        });
    }
}, ::Hooks.QueueBucket.Late);
