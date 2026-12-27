this.free_cultist_prisoner_action <- this.inherit("scripts/factions/faction_action", {
	m = {},
	function create()
	{
		this.m.ID = "free_cultist_prisoner_action";
		this.m.Cooldown = this.World.getTime().SecondsPerDay * this.Const.CultistConfig.ContractCooldownDays;
		this.m.IsStartingOnCooldown = false;
		this.m.IsSettlementsRequired = true;
		this.faction_action.create();

	}

	function onUpdate( _faction )
	{
		if (!_faction.isReadyForContract())
		{
			return;
		}

		if (_faction.getPlayerRelation() <= 25)
		{
			return;
		}

		if (this.World.Assets.getBusinessReputation() < 750)
		{
			return;
		}
		if (!this.World.Ambitions.getAmbition("ambition.make_nobles_aware").isDone())
		{
			return;
		}
		local rngToBeat = this.World.FactionManager.isGreaterEvil() ? 30 : 50;
		if (this.Math.rand(1, 100) > rngToBeat)
		{
			if (::LocalDavkul.Debug) ::LocalDavkul.log("Didnt beat rng ", "mod_cultists")
			return;
		}

		if (::LocalDavkul.prisonLairs(_faction).len() == 0) return;
		this.m.Score = 1;
	}

	function onClear()
	{
	}

	function onExecute( _faction )
	{
		local contract = this.new("scripts/contracts/contracts/free_cultist_prisoner_contract");
		contract.setFaction(_faction.getID());
		contract.setEmployerID(_faction.getRandomCharacter().getID());
		if (!contract.setDestination(_faction)) return;
		this.World.Contracts.addContract(contract);
		if (::LocalDavkul.Debug) ::LocalDavkul.log("free prisoner action added to faction: " + _faction.getName(), "mod_cultists")
	}

});
