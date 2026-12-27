// cultist_faction.nut
//
// Reforged + Hardened compatibility version.
//
// Changes vs original:
//   * Banner selection: on first onUpdate (guarded by m.Flags), pick a banner.
//     Default = banner_13 (vanilla cultist banner) when neither
//     mod_More_Flags_v1.6 nor mod_more_flags_2026 is installed.
//     With mod_More_Flags_v1.6: random pick from [103, 110, 111].
//     With mod_more_flags_2026 also installed: random pick from
//     [103, 110, 111, 128, 131].
//     Detection is by checking ::Const.PlayerBanners for marker entries
//     (those flag mods register by appending to that array directly).
//   * Save compatibility: m.Type is explicitly re-asserted in onDeserialize
//     to ::Const.FactionType.Cultists so it remains correct even if the
//     value changes between sessions (e.g. mods added/removed shifting the
//     numbering). m.Banner is now explicitly serialized so the chosen
//     banner persists across save/load.
//   * When the banner is decided after units already exist (existing
//     campaign migration path), all currently-spawned cultist parties have
//     their banner sprite re-skinned in the same pass.

this.cultist_faction <- this.inherit("scripts/factions/faction", {
	m = {},
	function create()
	{
		this.faction.create();
		this.m.Type = ::Const.FactionType.Cultists;
		this.m.Banner = 13;	// default; overridden by onUpdate banner-init pass
		this.m.Base = "world_base_07";
		this.m.TacticalBase = "bust_base_mod_cultist";
		this.m.CombatMusic = ::Const.Music.CultistTracks;
		this.m.PlayerRelation = 0.0;
		this.m.IsHidden = true;
		this.m.IsRelationDecaying = false;
		this.m.CanSpawnSettlement <- false;
		this.m.BannerPrefix = "banner_";
	}

	function onUpdate()
	{
		this.faction.onUpdate();

		// ------- One-time banner selection / migration --------------------
		// Runs on the first update of a fresh-spawned faction (new campaign)
		// AND on the first update of an existing-campaign faction loaded
		// from an old save (the flag was never set there either).
		if (!this.getFlags().get("davkul_banner_chosen"))
		{
			this.pickBannerFromAvailablePool();
			this.getFlags().set("davkul_banner_chosen", true);
		}

		// ------- Existing migration: legendary location attach ------------
		if (::World.Flags.get("spawnedLegendaryCultistLocation") && this.getFlags().get("addedLegendaryCultistLocation") == false)
		{
			foreach (location in ::World.EntityManager.getLocations())
			{
				if (::LocalDavkul.live(location) && location.m.TypeID == "location.cultist_legendary_camp")
				{
					this.getFlags().set("addedLegendaryCultistLocation", true);
					this.addSettlement(location, false);
					break;
				}
			}
		}

		if (::LocalDavkul.Debug)
		{
			foreach (location in this.getSettlements()) location.getSprite("selection").Visible = true;
			foreach (unit in this.m.Units) unit.getSprite("selection").Visible = true;
		}
	}

	// New: pick a banner number from whichever pool the user's More Flags
	// installation supports. Skinned across all existing parties + locations.
	function pickBannerFromAvailablePool()
	{
		local pool = [13];	// default fallback: vanilla cultist banner

		// mod_More_Flags_v1.6 ships banner_103 (among others, 100-126).
		// mod_more_flags_2026 ships additionally banner_127 .. banner_132.
		// Both mods directly push to ::Const.PlayerBanners at preload time
		// without registering as Hooks mods, so we detect them by the
		// presence of marker entries.
		local banners = ::Const.PlayerBanners;
		local hasV16 = banners.find("banner_103") != null;
		local has2026 = banners.find("banner_128") != null && banners.find("banner_131") != null;

		if (has2026)
		{
			pool = [103, 110, 111, 128, 131];
		}
		else if (hasV16)
		{
			pool = [103, 110, 111];
		}

		local chosen = pool[::Math.rand(0, pool.len() - 1)];
		this.m.Banner = chosen;
		if (::LocalDavkul.Debug) ::LocalDavkul.log("Cultist banner chosen: banner_" + chosen + " from pool of " + pool.len(), "mod_cultists");

		this.reskinAllUnitsWithCurrentBanner();
	}

	function reskinAllUnitsWithCurrentBanner()
	{
		local brush = this.getBannerSmall();

		// Re-skin every spawned party that belongs to this faction.
		foreach (unit in this.m.Units)
		{
			if (!::LocalDavkul.live(unit)) continue;
			local sprite = unit.getSprite("banner");
			if (sprite != null) sprite.setBrush(brush);
		}

		// Re-skin settlements (lairs / ritual sites / legendary location).
		foreach (settlement in this.getSettlements())
		{
			if (!::LocalDavkul.live(settlement)) continue;
			settlement.setBanner(brush);
		}
	}

	function addTrait(_list)
	{
		this.m.Deck = [];
		foreach (c in _list)
		{
			local card = ::new(c);
			card.setFaction(this);
			this.m.Deck.push(card);
		}
	}

	function getLairs()
	{
		local lairs = [];
		foreach (location in this.getSettlements())
		{
			if (::LocalDavkul.live(location) && location.m.TypeID == "location.cultist_camp")
			{
				lairs.push(location);
			}
		}
		return lairs;
	}

	function hasLairs()
	{
		return this.getLairs().len() != 0;
	}

	function getLegendary()
	{
		foreach (location in this.getSettlements())
		{
			if (::LocalDavkul.live(location) && location.m.TypeID == "location.cultist_legendary_camp")
			{
				return location;
			}
		}
	}

	function getSettlementSpawn()
	{
		local smallcount = 0;
		local settlements = this.getLairs();
		foreach (settlement in settlements)
		{
			if (settlement.m.Size < 3) smallcount++;
		}
		return smallcount < ::Const.CultistConfig.MaxLairsInDevelopment;
	}

	function isReadyToSpawnUnit()
	{
		return this.m.Units.len() <= 4;
	}

	function recomputeFanatics(_spawnlist, _overwriteOdds = null)
	{
		local timeScalingFanaticOdds = 0.01 * ::Math.maxf(
			::Const.CultistConfig.EnlightenedFanaticMinOdds,
			::Const.CultistConfig.EnlightenedFanaticMaxOdds * ::Math.minf(
				1.0, ::World.getTime().Days / ::Const.CultistConfig.EnlightenedFanaticMaxDay
			)
		);
		if (_overwriteOdds != null) timeScalingFanaticOdds = _overwriteOdds;
		local enlightened, fanaticOddsFinal, partyResources, partyFanaticOdds, enlightenedNum;
		local highestPartyResources = _spawnlist[_spawnlist.len() - 1].Cost;
		foreach (party in _spawnlist)
		{
			if (party.Fanatics == 0) continue;
			partyResources = party.Cost;
			partyFanaticOdds = (partyResources.tofloat() / highestPartyResources.tofloat()) * 0.4;
			fanaticOddsFinal = partyFanaticOdds + timeScalingFanaticOdds;
			enlightenedNum = ::Math.floor(party.Fanatics * fanaticOddsFinal);

			foreach (troop in party.Troops)
			{
				if (troop.Type == ::Const.World.Spawn.Troops.Cultist_Fanatic)
				{
					troop.Num = party.Fanatics - enlightenedNum;
				}
				if (troop.Type == ::Const.World.Spawn.Troops.Cultist_Fanatic_Enlightened)
				{
					troop.Num = enlightenedNum;
				}
			}
		}
	}

	function spawnEntity(_tile, _name, _uniqueName, _template, _resources, _minibossify = 0)
	{
		// _minibossify is accepted only to match the signature Reforged
		// introduced via its hookTree on `faction.spawnEntity` (nested
		// tooltips system). Without this parameter declared, the call
		// chain Reforged-wrap → __original = cultist_faction.spawnEntity
		// crashes with "wrong number of parameters" the moment the world
		// tries to spawn any cultist party. We ignore the value: cultists
		// have their own architecture (priests/sacrifices), so vanilla
		// miniboss promotion does not apply to them by design.
		this.recomputeFanatics(_template);
		local party = ::World.spawnEntity("scripts/entity/world/cultist_party", _tile.Coords);
		party.setFaction(this.getID());

		if (_uniqueName)
		{
			_name = this.getUniqueName(_name);
		}

		party.setName(_name);
		local t;

		if (_template != null)
		{
			t = ::Const.World.Common.assignTroops(party, _template, _resources);
		}

		party.getSprite("base").setBrush(this.m.Base);

		if (t != null)
		{
			party.getSprite("body").setBrush(t.Body);
		}
		if (_resources <= 150) party.getSprite("body").setBrush("figure_cultists_mod_02");
		else if (_resources <= 300) party.getSprite("body").setBrush("figure_cultists_mod_03");
		else party.getSprite("body").setBrush("figure_cultists_mod_01");

		if (this.m.BannerPrefix != "")
		{
			party.getSprite("banner").setBrush(this.getBannerSmall());
		}

		this.addUnit(party);
		return party;
	}

	function getBannerSmall()
	{
		return this.m.BannerPrefix + (this.m.Banner < 10 ? "0" + this.m.Banner : this.m.Banner);
	}

	function onSerialize(_out)
	{
		this.faction.onSerialize(_out);
		_out.writeBool(this.m.CanSpawnSettlement);
		// New in compat version: persist the chosen banner explicitly
		// (the base faction class may or may not serialize m.Banner,
		// depending on vanilla / Reforged version -- we cover ourselves).
		_out.writeI32(this.m.Banner);
	}

	function onDeserialize(_in)
	{
		this.faction.onDeserialize(_in);
		this.m.CanSpawnSettlement = _in.readBool();

		// New: explicitly restore the persisted banner. We tolerate older
		// saves that don't have the extra I32 by wrapping in try/catch -- if
		// the read fails, m.Banner stays at the value set by base
		// onDeserialize / create() defaults and onUpdate will eventually
		// re-pick from the pool if the flag was never set.
		try
		{
			this.m.Banner = _in.readI32();
		}
		catch (_e)
		{
			if (::LocalDavkul.Debug) ::LocalDavkul.log("legacy save: m.Banner not serialized by this version, will rely on flag-driven pick", "mod_cultists");
		}

		// Save-compat: enforce current FactionType, in case the numeric
		// value shifted between sessions due to mods being added/removed
		// (this would otherwise break getFactionOfType lookups).
		this.m.Type = ::Const.FactionType.Cultists;

		this.addTrait(::Const.CultistTraits);
	}

});
