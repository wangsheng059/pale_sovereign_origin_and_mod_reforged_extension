// Pale Sovereign overworld vanilla / DLC / Reforged event blocklist & filters.
// Applies strictly while Pale Sovereign origin (S.isActive()) is active; other origins remain untouched.
local S = ::PaleSovereign, mod = S.Mod;

// Group A (20): Full block (m.Score = 0) in Pale Sovereign origin.
S.BlockedVanillaEvents <- [
    // Holy / crusade / piety clashes (7)
    "scripts/events/events/crisis/undead_crusader_event",
    "scripts/events/events/dlc2/monk_crafts_holy_water_event",
    "scripts/events/events/childrens_crusade_event",
    "scripts/events/events/religious_peasants_event",
    "scripts/events/events/travelling_monk_event",
    "scripts/events/events/dlc8/oathtaker_mistaken_identity_event",
    "scripts/events/events/rf_oathtakers_take_oaths_in_regular_origins_event",
    // Anti-undead trait conflicts with living_bond.nut (3)
    "scripts/events/events/dlc2/hate_undead_event",
    "scripts/events/events/dlc2/fear_undead_event",
    "scripts/events/events/dlc2/lose_fear_undead_event",
    // Undead crisis / rival cult / Davkul conversion / burial clashes (8)
    "scripts/events/events/crisis/undead_zombie_in_granary_event",
    "scripts/events/events/dlc4/crisis/undead_boy_who_cried_event",
    "scripts/events/events/cultist_finale_event",
    "scripts/events/events/cultist_vs_uneducated_event",
    "scripts/events/events/cultist_vs_old_gods_event",
    "scripts/events/events/dlc4/cultist_origin_vs_uneducated_event",
    "scripts/events/events/dlc4/cultist_origin_vs_old_gods_event",
    "scripts/events/events/warriors_death_event",
    // Undignified sellsword tone clashes (2)
    "scripts/events/events/dlc2/brawl_event",
    "scripts/events/events/dlc2/bird_shits_on_sellsword_event"
];

// Group B1 (13): Living-biology / habit / nightmare events — exclude permanent undead & soulbound.
S.LivingOnlyVanillaEvents <- [
    "scripts/events/events/sickness_event",
    "scripts/events/events/dlc6/desert_heat_event",
    "scripts/events/events/dlc6/desert_bugbite_event",
    "scripts/events/events/dlc2/march_wear_and_tear_event",
    "scripts/events/events/dlc2/glutton_eats_apple_event",
    "scripts/events/events/spartan_should_eat_more_event",
    "scripts/events/events/oldguard_becomes_drunkard_event",
    "scripts/events/events/drunkard_loses_stuff_event",
    "scripts/events/events/dlc2/gain_addiction_event",
    "scripts/events/events/dlc2/addict_steals_potion_event",
    "scripts/events/events/dlc2/ailing_recovers_event",
    "scripts/events/events/dlc2/alp_nightmare1_event",
    "scripts/events/events/dlc2/alp_nightmare2_event"
];

// Group B2 (3): Food-morale events — require at least 3 living brothers in Pale Sovereign.
S.FoodMoraleVanillaEvents <- [
    "scripts/events/events/no_food_event",
    "scripts/events/events/no_food_variety_event",
    "scripts/events/events/good_food_variety_event"
];

S.LivingRosterDepth <- 0;

S.withLivingRoster <- function( _fn )
{
    if (this.LivingRosterDepth > 0)
        return _fn();
    this.LivingRosterDepth += 1;
    local origGetRoster = ::World.getPlayerRoster;
    local wrapped = [];
    ::World.getPlayerRoster = function()
    {
        local r = origGetRoster.call(::World);
        if (r != null)
        {
            local seen = false;
            foreach (e in wrapped)
                if (e.Roster == r)
                {
                    seen = true;
                    break;
                }
            if (!seen)
            {
                local rOrig = r.getAll;
                local filtered = function()
                {
                    local all = rOrig.call(this);
                    return all.filter(@(_, bro) !S.isUndeadBrother(bro));
                };
                wrapped.push({ Roster = r, Orig = rOrig });
                r.getAll = filtered;
            }
        }
        return r;
    };
    local ret = null;
    local err = null;
    try { ret = _fn(); }
    catch (e) { err = e; }
    ::World.getPlayerRoster = origGetRoster;
    foreach (entry in wrapped)
        entry.Roster.getAll = entry.Orig;
    this.LivingRosterDepth -= 1;
    if (err != null)
        throw err;
    return ret;
};

S.countLivingBrothers <- function()
{
    local count = 0;
    local roster = ::World.getPlayerRoster();
    if (roster == null)
        return 0;
    foreach (bro in roster.getAll())
        if (!this.isUndeadBrother(bro))
            count += 1;
    return count;
};

S.wrapScreenOptionsWithLivingRoster <- function( _scr )
{
    if (_scr == null || typeof _scr != "table" || !("Options" in _scr) || typeof _scr.Options != "array")
        return;
    foreach (opt in _scr.Options)
    {
        if (opt == null || typeof opt != "table" || ("PaleLivingOptWrapped" in opt) || !("getResult" in opt) || typeof opt.getResult != "function")
            continue;
        local origGetResult = opt.getResult;
        opt.PaleLivingOptWrapped <- true;
        opt.getResult = function( _ev )
        {
            if (!S.isActive())
                return origGetResult.call(this, _ev);
            local self = this;
            return S.withLivingRoster(@() origGetResult.call(self, _ev));
        };
    }
};

S.wrapScreenStartsWithLivingRoster <- function( _event )
{
    if (_event == null || !("m" in _event) || !("Screens" in _event.m) || typeof _event.m.Screens != "array")
        return;
    foreach (scr in _event.m.Screens)
    {
        if (scr == null || typeof scr != "table")
            continue;
        S.wrapScreenOptionsWithLivingRoster(scr);
        if (("start" in scr) && typeof scr.start == "function")
        {
            local origStart = scr.start;
            scr.start = function( _ev )
            {
                if (!S.isActive())
                    return origStart.call(this, _ev);
                local self = this;
                local res = S.withLivingRoster(@() origStart.call(self, _ev));
                S.wrapScreenOptionsWithLivingRoster(self);
                return res;
            };
        }
    }
};

// Group A hooks
foreach (evPath in S.BlockedVanillaEvents)
{
    mod.hook(evPath, function(q)
    {
        q.onUpdateScore = @(__original) function()
        {
            if (S.isActive())
            {
                this.m.Score = 0;
                return;
            }
            return __original();
        };
    });
}

// Group B1 hooks: filter permanent undead & soulbound out of candidate selection and screen execution.
foreach (evPath in S.LivingOnlyVanillaEvents)
{
    mod.hook(evPath, function(q)
    {
        q.create = @(__original) function()
        {
            __original();
            S.wrapScreenStartsWithLivingRoster(this);
        };

        q.onUpdateScore = @(__original) function()
        {
            if (!S.isActive())
                return __original();
            local self = this;
            S.withLivingRoster(@() __original.call(self));
            if (this.m.Score > 0)
            {
                foreach (k, v in this.m)
                {
                    if (v != null && (typeof v == "table" || v instanceof ::WeakTableRef) && S.isUndeadBrother(v))
                    {
                        this.m.Score = 0;
                        try { this.onClear(); } catch (eClear) {}
                        break;
                    }
                }
            }
        };
    });
}

// Group B2 hooks: require >= 3 living brothers in Pale Sovereign; also keep screen effects off undead brothers.
foreach (evPath in S.FoodMoraleVanillaEvents)
{
    mod.hook(evPath, function(q)
    {
        q.create = @(__original) function()
        {
            __original();
            S.wrapScreenStartsWithLivingRoster(this);
        };

        q.onUpdateScore = @(__original) function()
        {
            if (!S.isActive())
                return __original();
            if (S.countLivingBrothers() < 3)
            {
                this.m.Score = 0;
                return;
            }
            local self = this;
            return S.withLivingRoster(@() __original.call(self));
        };
    });
}
