::Conquest.HookMod.hook("scripts/entity/world/settlement", function(q) {
	q.setOwner = @(__original) function( ... )
	{
		local watch = this.getFlags().has("FH_Owner") || this.getFlags().has("FH_UID") || this.getFlags().has("ConquestCaptureDay")
			|| (::Conquest.Battle != null && !::Conquest.Battle.Target.isNull() && ::Conquest.Battle.Target.getID() == this.getID());
		local old = watch ? ::Conquest.ownerID(this) : -1;
		local args = [this];
		args.extend(vargv);
		local result = __original.acall(args);
		if (watch) ::Conquest.observeOwner(this, old);
		return result;
	}
	q.getBuyPriceMult = @(__original) function()
	{
		local p = __original();
		return ::Conquest.isOwnedByPlayer(this) ? p * ::Conquest.getBuyMult(this) : p;
	}

	q.getSellPriceMult = @(__original) function()
	{
		local p = __original();
		return ::Conquest.isOwnedByPlayer(this) ? p * ::Conquest.getSellMult(this) : p;
	}

	q.onUpdate = @(__original) function()
	{
		__original();

		if (!this.m.IsActive) return;
		local flags = this.getFlags(), key = flags.get("ConquestBuild");
        local due = flags.has("ConquestTradeDue");
        if ((due && ::World.getTime().Days >= flags.getAsInt("ConquestTradeDue"))
            || (!due && flags.getAsInt("ConquestTrade") >= ::Conquest.tradeThreshold() && ::Conquest.tradeOpen(this)))
            ::Conquest.tradeCredit(this, 0, ::World.getTime().Days);
		// A work order cannot finish until its due day. Resolve its definition
		// only then, including if the calendar has advanced by several days.
		if (key != false && key != "" && ::World.getTime().Days >= flags.get("ConquestBuildDay"))
			::Conquest.updateConstruction(this);
	}
});
