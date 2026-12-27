this.cultist_party <- this.inherit("scripts/entity/world/party", {
	function onCombatLost()
	{
		::LocalDavkul.queueRescue(this);
		this.party.onCombatLost();
	}
});
