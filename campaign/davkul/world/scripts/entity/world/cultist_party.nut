this.cultist_party <- this.inherit("scripts/entity/world/party", {
	function onCombatLost()
	{
		local rescued = ::LocalDavkul.queueRescue(this);
		::LocalDavkul.linkNotice("lost",this,null,null,rescued);
		this.party.onCombatLost();
	}
});
