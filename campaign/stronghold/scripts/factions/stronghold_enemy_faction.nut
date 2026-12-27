this.stronghold_enemy_faction <- this.inherit("scripts/factions/faction", {
	// used for base attacks
	m = {
		HairColor = 0,
		Traits = [],
		Deck = []
	},

	function create()
	{
		this.faction.create();
		this.m.Type = this.Const.FactionType.StrongholdEnemies;
		this.m.Base = "world_base_10";
		this.m.TacticalBase = "bust_base_beasts";
		this.m.CombatMusic = this.Const.Music.BeastsTracks;
		this.m.Footprints = this.Const.BeastFootprints;
		this.m.IsHidden = true;
		this.m.PlayerRelation = 0.0;
		this.m.IsRelationDecaying = false;
		this.addTrait(this.Stronghold.EnemyFactionActions);
	}

	function addTrait( _t )
	{
		// on deserialize
		if (typeof _t == "integer")
		{
			this.m.Traits.push(_t);
		}
		// on init
		else
		{
			//add orders to the faction, during upgrades
			this.m.Deck = []
			foreach( c in _t )
			{
				local card = this.new(c);
				card.setFaction(this);
				this.m.Deck.push(card);
			}
		}
	}

	function copyLooks(_faction)
	{
		this.m.Base = _faction.m.Base;
		this.m.TacticalBase = _faction.m.TacticalBase;
		this.m.CombatMusic = _faction.m.CombatMusic;
		this.m.Footprints = _faction.m.Footprints;
		this.m.Traits =  clone _faction.m.Traits;
		this.m.Banner = _faction.m.Banner;
		this.m.Name = _faction.m.Name;
	}

	function getBannerSmall()
	{
		return "banner_noble_" + (this.m.Banner < 10 ? "0" + this.m.Banner : this.m.Banner);
	}

	function isAlliedWithPlayer()
	{
		return false;
	}

	function addPlayerRelation( _r, _reason = "" )
	{
	}

	function addPlayerRelationEx( _r, _reason = "" )
	{
	}

	function spawnEntity( _tile, _name, _uniqueName, _template, _resources, _minibossify = 0 )
	{
		//same as vanilla
		local party = this.World.spawnEntity("scripts/entity/world/party", _tile.Coords);
		party.setFaction(this.getID());

		if (_uniqueName)
		{
			_name = this.getUniqueName(_name);
		}

		party.setName(_name);
		local t;

		if (_template != null)
		{
			//except for this line, allowing more than unit cap
			t = this.assignTroops(party, _template, _resources);
		}

		party.getSprite("base").setBrush(this.m.Base);

		if (t != null)
		{
			party.getSprite("body").setBrush(t.Body);
		}

		if (this.m.BannerPrefix != "")
		{
			party.getSprite("banner").setBrush(this.m.BannerPrefix + (this.m.Banner < 10 ? "0" + this.m.Banner : this.m.Banner));
		}

		this.addUnit(party);
		return party;
	}

	function assignTroops ( _party, _partyList, _resources, _weightMode = 1)
	{
		//this function circumvents the max party sizes. initially had it used universally, now only during  specific calls
		local max_resources = _resources;
		local selected_party;
		while (_resources > 15)
		{
			selected_party = this.Const.World.Common.assignTroops( _party, _partyList, _resources, _weightMode = 1)
			foreach (t in _party.m.Troops)
			{
				_resources -= t.Cost;
			}
		}
		_party.updateStrength();
		return selected_party;
	}

	// Curated elite troop pool shared by unit padding and 1-for-1 strength upgrades for 20-30 man siege armies.
	function getEliteSiegeSpecs( _factionType = null )
	{
		local FT = ::Const.FactionType;
		if (_factionType == FT.NobleHouse)
			return [
				{ Key = "RF_KnightAnointed", Max = 3 }, { Key = "Knight", Max = 4 },
				{ Key = "RF_Marshal", Max = 2 }, { Key = "Greatsword", Max = 7 },
				{ Key = "RF_ManAtArms", Max = 7 }, { Key = "RF_FootmanHeavy", Max = 7 },
				{ Key = "RF_BillmanHeavy", Max = 6 }, { Key = "RF_ArbalesterHeavy", Max = 5 },
				{ Key = "Sergeant", Max = 2 }
			];
		if (_factionType == FT.OrientalCityState)
			return [
				{ Key = "Gladiator", Max = 6 }, { Key = "Officer", Max = 6 },
				{ Key = "Assassin", Max = 6 }, { Key = "Gunner", Max = 5 },
				{ Key = "Conscript", Max = 8 }
			];
		if (_factionType == FT.Barbarians)
			return [
				{ Key = "BarbarianChosen", Max = 4 }, { Key = "BarbarianChampion", Max = 9 },
				{ Key = "BarbarianUnholdFrost", Max = 4 }, { Key = "BarbarianUnhold", Max = 4 },
				{ Key = "BarbarianMarauder", Max = 8 }
			];
		if (_factionType == FT.Orcs)
			return [
				{ Key = "OrcWarlord", Max = 3 }, { Key = "OrcWarrior", Max = 12 },
				{ Key = "OrcBerserker", Max = 8 }
			];
		if (_factionType == FT.Goblins)
			return [
				{ Key = "GoblinOverseer", Max = 5 }, { Key = "GoblinShaman", Max = 5 },
				{ Key = "GoblinAmbusher", Max = 9 }, { Key = "GoblinWolfrider", Max = 8 }
			];
		if (_factionType == FT.OrientalBandits)
			return [
				{ Key = "Executioner", Max = 7 }, { Key = "DesertDevil", Max = 7 },
				{ Key = "DesertStalker", Max = 6 }, { Key = "NomadLeader", Max = 4 },
				{ Key = "NomadOutlaw", Max = 8 }
			];
		if (_factionType == FT.Zombies || _factionType == FT.Undead)
			return [
				{ Key = "RF_VampireLord", Max = 3 }, { Key = "Vampire", Max = 5 },
				{ Key = "RF_Banshee", Max = 3 }, { Key = "RF_ZombieOrcWarlord", Max = 3 },
				{ Key = "RF_ZombieHero", Max = 7 }, { Key = "RF_ZombieOrcWarrior", Max = 6 },
				{ Key = "ZombieKnight", Max = 7 }, { Key = "Ghost", Max = 4 }
			];
		return [
			{ Key = "RF_BanditBaron", Max = 3 }, { Key = "BanditLeader", Max = 3 },
			{ Key = "HedgeKnight", Max = 3 }, { Key = "RF_BanditHighwayman", Max = 6 },
			{ Key = "RF_BanditMarauder", Max = 8 }, { Key = "BanditRaider", Max = 8 }
		];
	}

	// Elite siege spawner (20-30 men, high effective strength, >= _minChampions promoted strictly in-place).
	function spawnCompactEliteSiegeParty( _tile, _name, _uniqueName, _template, _baseResources, _factionType = null, _minChampions = 2 )
	{
		local party = this.World.spawnEntity("scripts/entity/world/party", _tile.Coords);
		party.setFaction(this.getID());
		if (_uniqueName)
			_name = this.getUniqueName(_name);
		party.setName(_name);

		local baseRes = ::Math.max(40.0, _baseResources.tofloat());
		local targetRes = ::Math.max(baseRes * 2.6, 420.0);
		local desiredUnits = ::Math.min(30, ::Math.max(20, ::Math.round(19.0 + baseRes / 32.0)));
		local figure = "";
		local usedDynamic = false;

		if (_template != null && ("DynamicSpawns" in getroottable()) && ::DynamicSpawns != null)
		{
			local eliteDyn = ::DynamicSpawns.Static.retrieveDynamicParty(_template, targetRes, party);
			if (eliteDyn != null)
			{
				eliteDyn.HardMax = desiredUnits;
				eliteDyn.UpgradeChance = 100;
				eliteDyn.spawn(targetRes);
				foreach (tr in eliteDyn.getTroops())
				{
					for (local i = 0; i < tr.Num; i++)
						::Const.World.Common.addTroop(party, tr, false, 0);
				}
				figure = eliteDyn.getFigure();
				try { party.m.MovementSpeedMult = eliteDyn.MovementSpeedMult; } catch (_e) {}
				try { party.m.VisibilityMult = eliteDyn.VisibilityMult; } catch (_e) {}
				try { party.m.VisionMult = eliteDyn.VisionMult; } catch (_e) {}
				usedDynamic = true;
			}
		}

		if (!usedDynamic && _template != null)
		{
			local t = this.assignTroops(party, _template, targetRes);
			if (t != null && ("Body" in t))
				figure = t.Body;
		}

		// Guarantee headcount lands cleanly in [desiredUnits, 30] (always within 20-30).
		this.padSiegePartyUnits(party, desiredUnits, _factionType);
		this.clampSiegePartyMax(party, 30);

		party.updateStrength();
		this.upgradeTroopsForCompactStrength(party, targetRes, _factionType);

		local desiredChamps = ::Math.max(2, _minChampions);
		if (targetRes >= 650.0)
			desiredChamps = ::Math.max(desiredChamps, 3);
		if (party.m.Strength < targetRes * 0.90)
		{
			local deficit = targetRes * 0.96 - party.m.Strength;
			local extra = ::Math.min(2, ::Math.max(1, ::Math.floor(deficit / 65.0)));
			desiredChamps = ::Math.min(5, desiredChamps + extra);
		}
		// Strictly in-place promotion (1-for-1 replacement, preserves 20-30 headcount).
		this.ensureMinChampions(party, desiredChamps, _factionType);

		party.getSprite("base").setBrush(this.m.Base);
		if (figure != null && figure != "")
			party.getSprite("body").setBrush(figure);
		if (this.m.BannerPrefix != "")
			party.getSprite("banner").setBrush(this.m.BannerPrefix + (this.m.Banner < 10 ? "0" + this.m.Banner : this.m.Banner));

		party.updateStrength();
		this.addUnit(party);
		return party;
	}

	// Pad under-sized siege parties up to _minUnits using solid faction elites/core troops.
	function padSiegePartyUnits( _party, _minUnits, _factionType = null )
	{
		if (_party == null)
			return;
		local troops = null;
		try { troops = _party.m.Troops; } catch (_e) { return; }
		if (troops == null || troops.len() >= _minUnits)
			return;
		local T = ::Const.World.Spawn.Troops;
		local specs = this.getEliteSiegeSpecs(_factionType);
		local pool = [];
		foreach (sp in specs)
		{
			if (sp.Key in T && typeof T[sp.Key] == "table" && ("Script" in T[sp.Key]) && ("Cost" in T[sp.Key]))
				pool.push({ Def = T[sp.Key], Max = sp.Max });
		}
		if (pool.len() == 0)
			return;

		local guard = 0;
		while (troops.len() < _minUnits && guard < 40)
		{
			guard++;
			local scriptCounts = {};
			foreach (tr in troops)
			{
				if ("Script" in tr)
					scriptCounts[tr.Script] <- (tr.Script in scriptCounts ? scriptCounts[tr.Script] : 0) + 1;
			}
			local candidates = [];
			foreach (item in pool)
			{
				local curCnt = (item.Def.Script in scriptCounts) ? scriptCounts[item.Def.Script] : 0;
				if (curCnt < item.Max)
					candidates.push(item.Def);
			}
			if (candidates.len() == 0)
				candidates.push(pool[pool.len() - 1].Def);
			local pick = candidates[::Math.rand(0, candidates.len() - 1)];
			::Const.World.Common.addTroop(_party, { Type = pick }, false, 0);
		}
		_party.updateStrength();
	}

	// Trim lowest-cost non-champion troops so headcount never exceeds _maxUnits (30).
	function clampSiegePartyMax( _party, _maxUnits )
	{
		if (_party == null)
			return;
		local troops = null;
		try { troops = _party.m.Troops; } catch (_e) { return; }
		if (troops == null)
			return;
		while (troops.len() > _maxUnits)
		{
			local lowIdx = -1;
			local lowCost = 99999;
			for (local i = 0; i < troops.len(); i++)
			{
				local tr = troops[i];
				if (("Variant" in tr) && tr.Variant > 0)
					continue;
				local c = ("Cost" in tr) ? tr.Cost : 0;
				if (c < lowCost)
				{
					lowCost = c;
					lowIdx = i;
				}
			}
			if (lowIdx < 0)
				break;
			troops.remove(lowIdx);
		}
	}

	// Replace lowest-cost troops 1-for-1 with faction elites until siege strength reaches target.
	function upgradeTroopsForCompactStrength( _party, _targetRes, _factionType = null )
	{
		if (_party == null)
			return;
		local troops = null;
		try { troops = _party.m.Troops; } catch (_e) { return; }
		if (troops == null || troops.len() == 0)
			return;
		local T = ::Const.World.Spawn.Troops;
		local specs = this.getEliteSiegeSpecs(_factionType);

		local pool = [];
		foreach (sp in specs)
		{
			if (sp.Key in T && typeof T[sp.Key] == "table" && ("Script" in T[sp.Key]) && ("Cost" in T[sp.Key]))
				pool.push({ Def = T[sp.Key], Max = sp.Max });
		}
		if (pool.len() == 0)
			return;

		local guard = 0;
		while (_party.m.Strength < _targetRes * 0.96 && guard < 36)
		{
			guard++;
			local lowIdx = -1;
			local lowCost = 99999;
			for (local i = 0; i < troops.len(); i++)
			{
				local tr = troops[i];
				if (("Variant" in tr) && tr.Variant > 0)
					continue;
				local c = ("Cost" in tr) ? tr.Cost : 0;
				if (c < lowCost)
				{
					lowCost = c;
					lowIdx = i;
				}
			}
			if (lowIdx < 0)
				break;

			local scriptCounts = {};
			foreach (tr in troops)
			{
				if ("Script" in tr)
					scriptCounts[tr.Script] <- (tr.Script in scriptCounts ? scriptCounts[tr.Script] : 0) + 1;
			}

			local candidates = [];
			foreach (item in pool)
			{
				if (item.Def.Cost <= lowCost)
					continue;
				local curCnt = (item.Def.Script in scriptCounts) ? scriptCounts[item.Def.Script] : 0;
				if (curCnt < item.Max)
					candidates.push(item.Def);
			}
			if (candidates.len() == 0)
				break;

			local pick = candidates[::Math.rand(0, candidates.len() - 1)];
			troops.remove(lowIdx);
			::Const.World.Common.addTroop(_party, { Type = pick }, false, 0);
			_party.updateStrength();
		}
	}

	// Guarantee at least _minCount champions in Stronghold siege/raid parties strictly in-place (zero headcount inflation).
	function ensureMinChampions( _party, _minCount = 2, _factionType = null )
	{
		if (_party == null)
			return;
		local troops = null;
		try { troops = _party.m.Troops; } catch (_e) { return; }
		if (troops == null)
			return;
		local champCount = 0;
		foreach (t in troops)
			if ("Variant" in t && t.Variant > 0)
				champCount++;
		if (champCount >= _minCount)
			return;

		local eligibleByScript = {};
		foreach (k, def in ::Const.World.Spawn.Troops)
		{
			if (typeof def == "table" && ("Script" in def) && ("Variant" in def) && def.Variant > 0)
			{
				if (!(def.Script in eligibleByScript) || def.Variant > eligibleByScript[def.Script].Variant)
					eligibleByScript[def.Script] <- def;
			}
		}

		local guard1 = 0;
		while (champCount < _minCount && guard1 < 12)
		{
			guard1++;
			local bestIdx = -1;
			local bestCost = -1;
			local bestDef = null;
			for (local i = 0; i < troops.len(); i++)
			{
				local tr = troops[i];
				if (("Variant" in tr) && tr.Variant > 0)
					continue;
				if (("Script" in tr) && (tr.Script in eligibleByScript))
				{
					local c = ("Cost" in tr) ? tr.Cost : 0;
					if (c > bestCost)
					{
						bestCost = c;
						bestIdx = i;
						bestDef = eligibleByScript[tr.Script];
					}
				}
			}
			if (bestIdx < 0 || bestDef == null)
				break;
			troops.remove(bestIdx);
			local added = ::Const.World.Common.addTroop(_party, { Type = bestDef }, false, 100);
			if (added != null && ("Variant" in added) && added.Variant > 0)
				champCount++;
		}

		if (champCount < _minCount)
		{
			local T = ::Const.World.Spawn.Troops;
			local FT = ::Const.FactionType;
			local fallbacks = ["RF_BanditBaron", "HedgeKnight", "Knight", "BanditLeader"];
			if (_factionType == FT.NobleHouse) fallbacks = ["RF_KnightAnointed", "Knight", "Greatsword", "RF_ManAtArms"];
			else if (_factionType == FT.OrientalCityState) fallbacks = ["Gladiator", "Officer"];
			else if (_factionType == FT.Barbarians) fallbacks = ["BarbarianChosen", "BarbarianChampion"];
			else if (_factionType == FT.Orcs) fallbacks = ["OrcWarlord", "OrcWarrior"];
			else if (_factionType == FT.Goblins) fallbacks = ["GoblinOverseer", "GoblinShaman", "GoblinAmbusher"];
			else if (_factionType == FT.OrientalBandits) fallbacks = ["Executioner", "DesertDevil", "NomadLeader", "DesertStalker"];
			else if (_factionType == FT.Zombies || _factionType == FT.Undead) fallbacks = ["RF_VampireLord", "RF_ZombieHero", "ZombieKnight", "Vampire", "RF_Banshee"];
			else if (_factionType == FT.Bandits) fallbacks = ["RF_BanditBaron", "BanditLeader", "HedgeKnight"];

			local validFallbacks = [];
			foreach (name in fallbacks)
			{
				if (name in T && ("Variant" in T[name]) && T[name].Variant > 0)
					validFallbacks.push(T[name]);
			}
			if (validFallbacks.len() > 0)
			{
				local guard2 = 0;
				while (champCount < _minCount && guard2 < 12)
				{
					guard2++;
					local lowIdx = -1;
					local lowCost = 99999;
					for (local i = 0; i < troops.len(); i++)
					{
						local tr = troops[i];
						if (("Variant" in tr) && tr.Variant > 0)
							continue;
						local c = ("Cost" in tr) ? tr.Cost : 0;
						if (c < lowCost)
						{
							lowCost = c;
							lowIdx = i;
						}
					}
					if (lowIdx >= 0)
						troops.remove(lowIdx);
					local pickDef = validFallbacks[(guard2 - 1) % validFallbacks.len()];
					local added = ::Const.World.Common.addTroop(_party, { Type = pickDef }, false, 100);
					if (added != null && ("Variant" in added) && added.Variant > 0)
						champCount++;
				}
			}
		}
		_party.updateStrength();
	}

	function onSerialize(_out)
	{
		this.faction.onSerialize(_out);
		_out.writeString(this.m.Base);
		_out.writeString(this.m.TacticalBase);
		_out.writeString(this.m.CombatMusic);
	}

	function onDeserialize(_in)
	{
		this.faction.onDeserialize(_in);
		this.m.Base = _in.readString();
		this.m.TacticalBase = _in.readString();
		this.m.CombatMusic = _in.readString();
	}
})
