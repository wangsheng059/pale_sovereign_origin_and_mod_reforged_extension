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
			this.printDebug("Didnt beat rng ", "mod_cultists")
			return;
		}

		local cultists = this.getCultists()
		if (cultists == null ||  !cultists.hasLairs()){
			// BUGFIX: original printDebug dereferenced cultists.m.Flags
			// and cultists.hasLairs() even when cultists == null, which
			// would crash if anyone enabled the mod_cultists debug flag.
			// Guard the dereference.
			if (cultists == null) {
				this.printDebug("free prisoner action: cultist faction not yet present", "mod_cultists")
			} else {
				this.printDebug("free prisoner action problem: no lairs (LegendaryLocationBeat=" + cultists.m.Flags.get("CultistLegendaryLocationBeat") + ")", "mod_cultists")
			}
			return
		}
		local lairExists = false
		foreach (lair in cultists.getLairs()){
			// BUGFIX: original debug print dereferenced lair.m.TargetSettlement
			// without a null check (then the actual check happened on the
			// line below). Reordered so the safe-check happens first.
			if (lair.m.Size > 1 && lair.m.TargetSettlement != null) {
				this.printDebug(format("checking lair for prisoner. Size: %i targetSettlement: %s faction: %s  targetfaction: %s", lair.getSize(),
					lair.m.TargetSettlement.getName(),
					_faction.getName(),
					lair.m.TargetSettlement.getFactionOfType(this.Const.FactionType.NobleHouse).getName()), "mod_cultists")

				if (lair.m.TargetSettlement.getFactionOfType(this.Const.FactionType.NobleHouse).getID() == _faction.getID()) {
					this.printDebug("lairExists " + lairExists, "mod_cultists")
					lairExists = true
				}
			}
		}
		if (!lairExists){
			this.printDebug("No lair? ", "mod_cultists")
			return
		}
		this.printDebug("free prisoner action score ", "mod_cultists")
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
		contract.setDestination(_faction);
		this.World.Contracts.addContract(contract);
		this.printDebug("free prisoner action added to faction: " + _faction.getName(), "mod_cultists")
	}

});

