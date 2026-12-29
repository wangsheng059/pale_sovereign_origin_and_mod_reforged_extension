::NorthMod.FathersWeapons <- {
	Base = {
		"weapon.fathers_sword"  : { Damage = 65, DamageMax = 85, Armor = 1.0,  Direct = 0.0,  Head = 5, Stamina = -12 },
		"weapon.fathers_axe"    : { Damage = 75, DamageMax = 90, Armor = 1.5,  Direct = 0.1,  Head = 0, Stamina = -16 },
		"weapon.fathers_mace"   : { Damage = 50, DamageMax = 70, Armor = 1.15, Direct = 0.1,  Head = 0, Stamina = -14 },
		"weapon.fathers_blade"  : { Damage = 60, DamageMax = 80, Armor = 1.1,  Direct = 0.1,  Head = 0, Stamina = -18 },
		"weapon.fathers_hammer" : { Damage = 45, DamageMax = 65, Armor = 1.8,  Direct = 0.1,  Head = 0, Stamina = -16 }
	},

	isFathersWeapon = function( _id )
	{
		return (_id in this.Base);
	},

	getCounts = function( _item )
	{
		local f = _item.getFlags();
		if (f.has("ImprovedFathersSword"))
		{
			return [f.getAsInt("ImprovedFathersSwordDamage"), f.getAsInt("ImprovedFathersSwordArmorPierce"), f.getAsInt("ImprovedFathersSwordHeadHit"), f.getAsInt("ImprovedFathersSwordFatigueMinus")];
		}

		local actor = _item.getContainer() != null ? _item.getContainer().getActor() : null;
		if (actor != null && actor.getFlags().get("IsPlayerCharacter"))
		{
			local a = actor.getFlags();
			local c = [a.getAsInt("ImprovedFathersSwordDamage"), a.getAsInt("ImprovedFathersSwordArmorPierce"), a.getAsInt("ImprovedFathersSwordHeadHit"), a.getAsInt("ImprovedFathersSwordFatigueMinus")];
			if (c[0] + c[1] + c[2] + c[3] > 0)
			{
				return c;
			}
		}

		return null;
	},

	syncFlags = function( _item, _actor )
	{
		local f = _item.getFlags();
		local a = _actor.getFlags();
		f.set("ImprovedFathersSword", a.getAsInt("ImprovedFathersSword"));
		f.set("ImprovedFathersSwordDamage", a.getAsInt("ImprovedFathersSwordDamage"));
		f.set("ImprovedFathersSwordArmorPierce", a.getAsInt("ImprovedFathersSwordArmorPierce"));
		f.set("ImprovedFathersSwordHeadHit", a.getAsInt("ImprovedFathersSwordHeadHit"));
		f.set("ImprovedFathersSwordFatigueMinus", a.getAsInt("ImprovedFathersSwordFatigueMinus"));
	},

	apply = function( _item )
	{
		if (_item == null || !(_item.m.ID in this.Base))
		{
			return;
		}

		local b = this.Base[_item.m.ID];
		local c = this.getCounts(_item);
		if (c == null)
		{
			return;
		}
		_item.m.RegularDamage = b.Damage + 8 * c[0];
		_item.m.RegularDamageMax = b.DamageMax + 8 * c[0];
		_item.m.ArmorDamageMult = b.Armor + 0.050001 * c[1];
		_item.m.DirectDamageAdd = b.Direct + 0.050001 * c[1];
		_item.m.ChanceToHitHead = b.Head + 10 * c[2];
		_item.m.StaminaModifier = b.Stamina + 2 * c[3];
		_item.m.FatigueOnSkillUse = -1 * c[3];
	}
};
