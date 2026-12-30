// Процветание своих городов: растёт от выполненных контрактов, снижает цены и найм.

::Conquest.MaxProsperity <- 20;

::Conquest.BadSituations <- [
	"situation.abducted_children", "situation.ambushed_trade_routes", "situation.besieged", "situation.conquered",
	"situation.disappearing_villagers", "situation.draught", "situation.greenskins", "situation.lost_at_sea",
	"situation.mine_cavein", "situation.moving_sands", "situation.raided", "situation.razed", "situation.refugees",
	"situation.sand_storm", "situation.short_on_food", "situation.sickness", "situation.slave_revolt",
	"situation.snow_storms", "situation.terrified_villagers", "situation.terrifying_nightmares",
	"situation.unhold_attacks", "situation.warehouse_burned_down"
];

::Conquest.GoodSituations <- [ "well_supplied", "safe_roads", "high_spirits" ];

::Conquest.getProsperity <- function( _s )
{
	local p = _s.getFlags().get("ConquestProsperity");
	return p == false ? 0 : p;
}

// Итоговые множители для своего города: база мода + пристройки + процветание.
::Conquest.getBuyMult <- function( _s )
{
	local n = _s.getActiveAttachedLocations().len();
	return ::Math.maxf(0.6, ::Conquest.BuyPriceMult - 0.04 * n - 0.01 * ::Conquest.getProsperity(_s));
}

::Conquest.getSellMult <- function( _s )
{
	local n = _s.getActiveAttachedLocations().len();
	return ::Math.minf(1.3, ::Conquest.SellPriceMult + 0.02 * n + 0.01 * ::Conquest.getProsperity(_s));
}

::Conquest.getHiringMult <- function( _s )
{
	return ::Math.maxf(0.5, ::Conquest.HiringCostMult - 0.02 * ::Conquest.getProsperity(_s));
}

// Выполнен контракт из своего города: беды уходят, приходит хорошая полоса.
::Conquest.onContractSuccess <- function( _s )
{
	local flags = _s.getFlags();
	local p = ::Math.min(::Conquest.MaxProsperity, ::Conquest.getProsperity(_s) + 1);
	flags.set("ConquestProsperity", p);
	local text = ::Conquest.T("contract_done") + p + "/" + ::Conquest.MaxProsperity + ".";

	foreach( sit in clone _s.getSituations() )
	{
		if (::Conquest.BadSituations.find(sit.getID()) != null)
		{
			text = text + ::Conquest.T("removed") + sit.getName() + ".";
			_s.removeSituationByID(sit.getID());
			break;
		}
	}

	local good = ::Conquest.GoodSituations[::Math.rand(0, ::Conquest.GoodSituations.len() - 1)];
	local sit = ::new("scripts/entity/world/settlements/situations/" + good + "_situation");
	_s.addSituation(sit);
	text = text + ::Conquest.T("added") + sit.getName() + ".";
	flags.set("ConquestLastResult", text);
	::logInfo("[Conquest] " + _s.getName() + ": " + text);
}

// 0.72 -> "-28%", 1.15 -> "+15%"
::Conquest.pct <- function( _mult )
{
	local d = ::Math.round((_mult - 1.0) * 100);
	return (d > 0 ? "+" : "") + d + "%";
}

// Civilian journeys grant credit only at the destination, once per party.
// The batch waits out the local cooldown without discarding overflow; contracts stay independent.
local C = ::Conquest;
C.tradeThreshold <- function()
{
    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign != null
        && "isActive" in ::PaleSovereign && ::PaleSovereign.isActive()
        && "followerLevel" in ::PaleSovereign && ::PaleSovereign.followerLevel("blood_steward") >= 6)
        return 5;
    return 6;
};
C.tradeEligible <- function(town)
{
    if (!this.canTarget(town)) return false;
    local flags = town.getFlags();
    return flags.get("IsMainBase") != true && flags.get("PaleConquestPending") != true
        && ["undead_city","border_keep","gilded_necropolis","goblin_necropolis"].find(flags.get("ConquestRole")) == null;
};
C.tradeOpen <- function(town)
{
    return this.tradeEligible(town) && !this.isBesieged(town) && !town.hasSituation("situation.besieged");
};
C.tradeCredit <- function(town, amount, day)
{
    local flags = town.getFlags();
    if (this.getProsperity(town) >= this.MaxProsperity)
    {
        flags.remove("ConquestTradeDue");
        flags.remove("ConquestTrade");
        return;
    }
    if (!this.tradeEligible(town))
    {
        // Permanently closed settlements (undead cities, necropolises, main bases) never reschedule daily trade ticks.
        flags.remove("ConquestTradeDue");
        return;
    }
    if (!this.tradeOpen(town))
    {
        // Temporarily besieged settlements defer their due check by one day.
        if (flags.has("ConquestTradeDue")) flags.set("ConquestTradeDue", day + 1);
        return;
    }
    local need = this.tradeThreshold();
    local balance = flags.getAsInt("ConquestTrade") + amount;
    local next = flags.getAsInt("ConquestNextTrade");
    if (balance >= need && day >= next)
    {
        local prosperity = this.getProsperity(town) + 1;
        flags.set("ConquestProsperity", prosperity);
        balance = prosperity >= this.MaxProsperity ? 0 : ::Math.max(0, balance - need);
        next = day + 10;
        flags.set("ConquestNextTrade", next);
        if (balance >= need)
            flags.set("ConquestTradeDue", next);
        else
            flags.remove("ConquestTradeDue");
    }
    else if (balance >= need)
    {
        flags.set("ConquestTradeDue", next);
    }
    else
    {
        flags.remove("ConquestTradeDue");
    }
    flags.set("ConquestTrade", ::Math.min(need * 2, balance));
};

local function trackJourney(script, points)
{
    C.HookMod.hook("scripts/factions/actions/" + script, function(q)
    {
        q.onExecute = @(__original) function(_faction)
        {
            local dest = this.m.Dest, start = this.m.Start, before = {};
            if (dest == null || start == null || ::MSU.isNull(dest) || ::MSU.isNull(start) || dest.getID() == start.getID())
                return __original(_faction);
            foreach (party in _faction.getUnits()) if (party != null && !::MSU.isNull(party)) before[party.getID()] <- true;
            local result = __original(_faction);
            foreach (party in _faction.getUnits())
            {
                if (party == null || ::MSU.isNull(party) || party.getID() in before || !party.isParty()) continue;
                local f = party.getFlags();
                if (f.has("FH_Cargo") || (f.get("IsCaravan") == true) != (points == 2)) continue;
                foreach (order in party.getController().getOrders())
                {
                    if (order.ClassName != "move_order" || order.m.TargetTile == null || order.m.TargetTile.ID != dest.getTile().ID) continue;
                    f.set("ConquestTradeDest", dest.getID());
                    f.set("ConquestTradeValue", points);
                    break;
                }
            }
            return result;
        };
    });
}
trackJourney("send_caravan_action", 2);
trackJourney("send_peasants_action", 1);

local function finishJourney(script, points)
{
    C.HookMod.hook("scripts/ai/world/orders/" + script, function(q)
    {
        q.onExecute = @(__original) function(_entity, _hasChanged)
        {
            local f = _entity.getFlags();
            if (f.getAsInt("ConquestTradeValue") != points || f.has("FH_Cargo"))
                return __original(_entity, _hasChanged);
            local town = ::World.getEntityByID(f.getAsInt("ConquestTradeDest"));
            if (town == null || ::MSU.isNull(town) || !town.isAlive() || !::isKindOf(town, "settlement")
                || !_entity.isAlive() || _entity.getTile().ID != town.getTile().ID)
                return __original(_entity, _hasChanged);
            local result = __original(_entity, _hasChanged);
            if (result || ::MSU.isNull(_entity) || !_entity.isAlive())
            {
                if (!::MSU.isNull(_entity)) f.remove("ConquestTradeValue");
                C.tradeCredit(town, points, ::World.getTime().Days);
            }
            return result;
        };
    });
}
finishJourney("unload_order", 2);
finishJourney("despawn_order", 1);
