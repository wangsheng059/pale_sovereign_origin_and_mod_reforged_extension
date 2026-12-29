::NorthMod.Heraldry <- {
	function padBanner( _banner )
	{
		if (_banner == null || typeof(_banner) != "integer")
		{
			return null;
		}

		return _banner < 10 ? "0" + _banner : "" + _banner;
	},

	function getFallbackBanner()
	{
		try
		{
			if (::World != null && ::World.FactionManager != null)
			{
				local houses = ::World.FactionManager.getFactionsOfType(::Const.FactionType.NobleHouse);

				foreach (h in houses)
				{
					if (h != null)
					{
						local banner = h.getBanner();

						if (banner != null)
						{
							return banner;
						}
					}
				}
			}
		}
		catch (e)
		{
		}

		return 2;
	},

	function isInvalidBanner( _banner )
	{
		if (_banner == null || typeof(_banner) != "integer" || _banner < 1)
		{
			return true;
		}

		try
		{
			if (::World != null && ::World.FactionManager != null)
			{
				local faction = ::World.FactionManager.getFactionOfType(::Const.FactionType.Barbarians);

				if (faction != null && faction.getBanner() == _banner)
				{
					return true;
				}
			}
		}
		catch (e)
		{
		}

		return false;
	},

	function normalizeBanner( _banner )
	{
		if (this.isInvalidBanner(_banner))
		{
			return this.getFallbackBanner();
		}

		return _banner;
	}
};
