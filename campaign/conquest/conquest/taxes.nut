// Налоги: раз в неделю каждый свой город приносит доход.
// День последнего сбора хранится в World.Statistics (флаги фракций не сохраняются в сейве).

::Conquest.TaxPeriodDays <- 7;
::Conquest.TaxBySize <- [ 0, 100, 200, 350 ];

::Conquest.getOwnedSettlements <- function()
{
	local realm = ::Conquest.getRealm();
	local ret = [];

	if (realm == null)
	{
		return ret;
	}

	foreach( s in realm.getSettlements() )
	{
		if (s.isAlive() && s.isActive() && ::Conquest.isOwnedByPlayer(s))
		{
			ret.push(s);
		}
	}

	return ret;
}

::Conquest.getTax <- function( _s )
{
	local baseTax = ::Conquest.TaxBySize[::Math.max(1, ::Math.min(3, _s.getSize()))];
	local tax = baseTax * (1.0 + 0.1 * ::Conquest.getProsperity(_s)) + 20 * _s.getActiveAttachedLocations().len();

	// В разорённом городе налоги собрать трудно.
	foreach( id in [ "situation.raided", "situation.razed", "situation.besieged" ] )
	{
		if (_s.hasSituation(id))
		{
			tax = tax * 0.5;
		}
	}

	return ::Math.round(tax);
}

::Conquest.updateTaxes <- function()
{
	local flags = ::World.Statistics.getFlags();
	local today = ::World.getTime().Days;
	local last = flags.get("ConquestLastTaxDay");

	if (last == false)
	{
		flags.set("ConquestLastTaxDay", today);
		return;
	}

	if (today - last >= ::Conquest.TaxPeriodDays)
	{
		flags.set("ConquestLastTaxDay", today);
		local total = 0;
		local lines = [];

		foreach( s in ::Conquest.getOwnedSettlements() )
		{
			local t = ::Conquest.getTax(s);
			total += t;
			lines.push(s.getName() + ": " + t);
		}

		local upkeep = ::Conquest.getGarrisonUpkeep();

		if (upkeep > 0)
		{
			total -= upkeep;
			lines.push(::Conquest.T("upkeep_line") + upkeep);
		}

		// Гарнизон гоняет разбойников: шанс снять одну беду в городе (25% за уровень).
		foreach( s in ::Conquest.getOwnedSettlements() )
		{
			local lvl = ::Conquest.getGarrisonLevel(s);

			if (lvl == 0 || ::Math.rand(1, 100) > ::Math.min(75, lvl * 25))
			{
				continue;
			}

			foreach( sit in clone s.getSituations() )
			{
				if (sit.getID() != "situation.besieged" && ::Conquest.BadSituations.find(sit.getID()) != null)
				{
					lines.push(s.getName() + ::Conquest.T("garrison_cleared") + sit.getName() + ::Conquest.T("garrison_cleared2"));
					s.removeSituationByID(sit.getID());
					break;
				}
			}
		}

		if (total != 0 || lines.len() != 0)
		{
			::World.Assets.addMoney(total);
			local pending = flags.get("ConquestTaxPending");
			flags.set("ConquestTaxPending", (pending == false ? 0 : pending) + total);
			flags.set("ConquestTaxText", ::Conquest.join(lines));
			flags.set("ConquestTaxReady", true);
			::logInfo("[Conquest] налоги: +" + total);
		}
	}
}

// Сообщение показываем, только когда на экране ничего нет (иначе отложим до следующего раза).
::Conquest.tryShowTaxes <- function()
{
	if (::World.Statistics.getFlags().get("ConquestTaxReady") != true || !::Conquest.isWorldFree())
	{
		return;
	}

	::World.Events.fire("event.conquest_taxes", false);
}

::Conquest.isWorldFree <- function()
{
	// Те же проверки, что делает сама игра перед событием (canFireEvent), плюс: не в бою и не в городе.
	// Без проверки на тактический бой окно события открывалось в несуществующем экране и зависало.
	local st = ::World.State;
	return st.m.CombatProperties == null && st.m.LastEnteredTown == null && !st.isInLoadingScreen() && ::World.Events.canFireEvent(true, true);
}
