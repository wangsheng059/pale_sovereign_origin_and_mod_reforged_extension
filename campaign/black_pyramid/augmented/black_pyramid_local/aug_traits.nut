::mods_hookExactClass("skills/traits/huge_trait", function(cls) {
	local origGetTooltip = cls.getTooltip;
	cls.getTooltip = function() {
		local ret = origGetTooltip.call(this);
		ret.push({
			id = 50,
			type = "text",
			icon = "ui/icons/special.png",
			text = "体型巨大的角色若拥有[color=" + ::Const.UI.Color.PositiveValue
				+ "]双武器斗士[/color]特技，便可在[color=" + ::Const.UI.Color.PositiveValue
				+ "]每只手[/color]中各自装备一把双手近战武器。"
		});
		return ret;
	}
});

::mods_hookExactClass("skills/traits/tiny_trait", function(cls) {

	// --------------------- weapon-list predicates ---------------------
	// Bound to cls so they're real methods reachable as
	// `this.isTinyMeleeWeapon(...)` inside the wrapped onUpdate below.
	//
	// Squirrel gotcha: writing a NEW slot on a class requires the
	// new-slot operator `<-`. Plain `cls.X = value` is ASSIGNMENT and
	// only works for an already-existing slot — otherwise the engine
	// throws "the index 'X' does not exist" (1.5.37 crash).
	cls.isTinyMeleeWeapon <- function( _item ) {
		local id = _item.getID();
		switch (id)
		{
			case "weapon.knife":
			case "weapon.dagger":
			case "weapon.goblin_notched_blade":
			case "weapon.rondel_dagger":
			case "weapon.qatal_dagger":
			case "weapon.short_sword":
			case "weapon.cruel_falchion":
			case "weapon.ancient_sword":
			case "weapon.fencing_sword":
			case "weapon.hatchet":
			case "weapon.hand_axe":
			case "weapon.axe":
			case "weapon.barbarian_axe":
			case "weapon.military_pick":
			case "weapon.wooden_stick":
			case "weapon.bludgeon":
			case "weapon.barbarian_mace":
			case "weapon.nomad_mace":
			case "weapon.goblin_staff":
			case "weapon.morning_star":
			case "weapon.light_southern_mace":
			case "weapon.heavy_southern_mace":
			case "weapon.mace":
				return true;
		}
		return false;
	};

	cls.isTinyRangedWeapon <- function( _item ) {
		local id = _item.getID();
		switch (id)
		{
			case "weapon.light_crossbow":
			case "weapon.short_bow":
			case "weapon.wonky_bow":
			case "weapon.goblin_bow":
			case "weapon.goblin_heavy_bow":
				return true;
		}
		// Любой гоблинский лук, включая famed/именные: их ID отличается
		// (weapon.named_goblin_heavy_bow и т.п.), поэтому точного совпадения выше
		// нет. Гейтим типом Bow — не-луки и гоблинские НЕ-луки (фальшион, пика) не
		// попадут; арбалеты тоже (у них отдельный WeaponType.Crossbow).
		if (_item.isWeaponType(::Const.Items.WeaponType.Bow)
			&& ("" + id).tolower().find("goblin") != null)
			return true;
		return false;
	};

	local origOnUpdate = cls.onUpdate;
	cls.onUpdate = function( _properties ) {
		origOnUpdate.call(this, _properties);

		// Always-on: sprite scale.
		local actor = this.getContainer().getActor();

		// Tiny Weapon Specialist: +5 Melee Skill on light melee mainhand,
		// +5 Ranged Skill on light ranged mainhand.
		if (actor == null || ::MSU.isNull(actor)) return;
		local mh = actor.getMainhandItem();
		if (mh == null) return;
		if (!mh.isItemType(::Const.Items.ItemType.Weapon)) return;

		if (this.isTinyMeleeWeapon(mh))
		{
			_properties.MeleeSkill += 5;
		}
		else if (this.isTinyRangedWeapon(mh))
		{
			_properties.RangedSkill += 5;
		}
	}

	local origGetTooltip = cls.getTooltip;
	cls.getTooltip = function() {
		local ret = origGetTooltip.call(this);
		ret.push({
			id = 50,
			type = "text",
			icon = "ui/icons/special.png",
			text = "体型微小的角色无法使用[color=" + ::Const.UI.Color.NegativeValue
				+ "]双手近战武器[/color]（如巨剑、长柄战锤、重型锤等），但可以正常使用双手[color="
				+ ::Const.UI.Color.PositiveValue + "]远程武器[/color]（弓、弩及重型投掷武器）。"
		});
		ret.push({
			id = 60,
			type = "text",
			icon = "ui/icons/melee_skill.png",
			text = "装备轻型近战武器（小刀、匕首、短剑、手斧、轻型钉头锤等）时获得[color=" + ::Const.UI.Color.PositiveValue + "]+5近战技能[/color]。"
		});
		ret.push({
			id = 61,
			type = "text",
			icon = "ui/icons/ranged_skill.png",
			text = "装备轻型远程武器（轻弩、短弓、猎弓、哥布林弓）时获得[color=" + ::Const.UI.Color.PositiveValue + "]+5远程技能[/color]。"
		});
		return ret;
	}
});
