// Company Finance History tracker (compacts automatically past 5000 transactions).

::CareerStats.MH.hook("scripts/states/world/asset_manager", function(q)
{
	q.m.CareerStats_FinanceHistory <- [];
	q.m.CareerStats_FinanceCompactDay <- -1;

	q.create = @(__original) function()
	{
		__original();
		this.m.CareerStats_FinanceHistory = [];
		this.m.CareerStats_FinanceCompactDay = -1;
	};

	local FINANCE_HISTORY_SOFT_CAP = 5000;

	q.addMoney = @(__original) function( _f )
	{
		local ret = __original(_f);
		if (!::CareerStats.IsLoading)
		{
			local curDay = -1;
			try { curDay = ::World.getTime().Days; } catch (e) {}

			if (_f != 0 && curDay >= 0)
			{
				try
				{
					this.m.CareerStats_FinanceHistory.push({
						day = curDay,
						balance = this.getMoney(),
						delta = _f
					});

					// The current day's records stay itemized. Once older days have been
					// compacted, another same-day transaction cannot compact them further.
					if (this.m.CareerStats_FinanceHistory.len() > FINANCE_HISTORY_SOFT_CAP
						&& this.m.CareerStats_FinanceCompactDay != curDay)
					{
						this.m.CareerStats_FinanceHistory =
							::CareerStats.compactFinanceHistory(this.m.CareerStats_FinanceHistory, 1);
						this.m.CareerStats_FinanceCompactDay = curDay;
					}
				}
				catch (e) {}
			}

			// Run daily strength/ring snapshots at most once per in-game day instead of on every coin transaction.
			if (curDay >= 0 && curDay != ::CareerStats._LastSnapshotDay)
			{
				try
				{
					if ("updateStrengthSnapshots" in ::CareerStats)
						::CareerStats.updateStrengthSnapshots(false);
				}
				catch (e) {}
			}
		}

		return ret;
	};
});
