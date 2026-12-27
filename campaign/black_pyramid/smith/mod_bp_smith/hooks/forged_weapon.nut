// ============================================================
// Black Pyramid: Smith — forged weapons
//
// A forged weapon is an ordinary instance of its weapon class; everything
// extra lives in item flags (see ::BPSmith.Keys), persisted by the BP item
// store. So all skills, masteries and mod compatibility stay intact.
//
//   * damage bonus — added to the wielder's properties, like Legacy's trusted
//     weapon bonus, but for whoever wields it (main hand only);
//   * custom name of a regular forged weapon — returned by getName();
//   * tooltip — "Forged by X" and the bonus line.
// ============================================================

::BPSmith.MH.hook("scripts/items/weapons/weapon", function(q) {

	q.getName = @(__original) function()
	{
		local custom = null;
		try {
			if (::BPSmith.getFlagInt(this, ::BPSmith.Keys.Forged) != 0)
				custom = ::BPSmith.getFlagStr(this, ::BPSmith.Keys.Name);
		} catch (e) {}
		return custom != null ? custom : __original();
	};

	q.onUpdateProperties = @(__original) function( _properties )
	{
		__original(_properties);
		try {
			if (::BPSmith.getFlagInt(this, ::BPSmith.Keys.Forged) != 1) return;
			// Only the main-hand weapon adds its bonus (an off-hand weapon from
			// BP Augmenteds sits in the Offhand slot) — same rule as Legacy.
			try { if (this.getCurrentSlotType() != ::Const.ItemSlot.Mainhand) return; } catch (eslot) {}
			_properties.DamageRegularMin += ::BPSmith.getFlagInt(this, ::BPSmith.Keys.BonMin);
			_properties.DamageRegularMax += ::BPSmith.getFlagInt(this, ::BPSmith.Keys.BonMax);
		} catch (e) {}
	};

	q.getTooltip = @(__original) function()
	{
		local ret = __original();
		try {
			// Tempering (anvil or an old Weapon Enchant Potion)
			local t = ::BPSmith.getTemperTotals(this);
			if (t != null)
				ret.push({ id = 122, type = "text", icon = "ui/icons/special.png",
					text = ::BPSmith.Tf("TemperLine", "" + t.Count, ::BPSmith.describeTemper(t)) });

			local kind = ::BPSmith.getFlagInt(this, ::BPSmith.Keys.Forged);
			if (kind == 0) return ret;

			if (kind == 1)
			{
				local k = ::BPSmith.Keys;
				ret.push({ id = 120, type = "text", icon = "ui/icons/special.png",
					text = ::BPSmith.Tf("ForgedBonus",
						"[color=" + ::Const.UI.Color.PositiveValue + "]" + ::BPSmith.getFlagInt(this, k.BonMin) + "[/color]",
						"" + ::BPSmith.getFlagInt(this, k.PctMin),
						"[color=" + ::Const.UI.Color.PositiveValue + "]" + ::BPSmith.getFlagInt(this, k.BonMax) + "[/color]",
						"" + ::BPSmith.getFlagInt(this, k.PctMax)) });
			}

			local smith = ::BPSmith.getFlagStr(this, ::BPSmith.Keys.Smith);
			if (smith != null)
				ret.push({ id = 121, type = "text", icon = "ui/icons/special.png", text = ::BPSmith.Tf("ForgedBy", smith) });
		} catch (e) {}
		return ret;
	};
});
