// Процветание своих городов: растёт от выполненных контрактов, снижает цены и найм.

::Conquest.MaxProsperity <- 10;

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
