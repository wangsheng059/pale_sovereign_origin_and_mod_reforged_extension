//spawns the base close to a village, only one || only spawns another one after previous is lvl3
this.drive_away_cultists_action <- this.inherit("scripts/factions/faction_action", {
	m = {},
	function create()
	{
		this.m.ID = "drive_away_cultists_action";
		this.m.Cooldown = this.World.getTime().SecondsPerDay * this.Const.CultistConfig.ContractCooldownDays;
		this.m.IsStartingOnCooldown = false;
		this.m.IsSettlementsRequired = true;
		this.faction_action.create();
	}

	function onUpdate( _faction )
	{
		local settlements = _faction.getSettlements();
		if (!settlements.len() || !::LocalDavkul.live(settlements[0]) || settlements[0].isIsolated()) return;
		local cultists = ::LocalDavkul.faction();
		if (cultists != null && cultists.isActive() && ::LocalDavkul.findLair(settlements[0]) != null)
			this.m.Score = 3;
	}

	function onClear()
	{
	}

	function onExecute( _faction )
	{
		local settlements = _faction.getSettlements();
		if (!settlements.len() || !::LocalDavkul.live(settlements[0])) return;
		local contract = this.new("scripts/contracts/contracts/drive_away_cultists_contract");
		contract.setFaction(_faction.getID());
		contract.setHome(_faction.getSettlements()[0]);
		contract.setEmployerID(_faction.getRandomCharacter().getID());
		if (!contract.setDestination()) return;
		this.World.Contracts.addContract(contract);
	}

});
