this.companions_tame <- this.inherit("scripts/skills/skill", {
	m = { acLastReject = "" },
	function create()
	{
		this.m.ID = "actives.companions_tame";
		this.m.Type = this.Const.SkillType.Active;
		this.m.Order = this.Const.SkillOrder.BeforeLast + 100;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsTargetingActor = true;
		this.m.IsUsingHitchance = false;

		this.m.ActionPointCost = 4;
		this.m.FatigueCost = 30;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;

		this.m.Name = "驯服野兽";
		this.m.Description = "尝试驯服相邻的野兽。失败后可以再次尝试。成功后野兽会被装备到兄弟的饰品栏，但在同一场战斗中无法放出。";
		this.m.Icon = "skills/tame_ac.png";
		this.m.IconDisabled = "skills/tame_sw_ac.png";
		this.m.SoundOnUse = ["sounds/dice_01.wav", "sounds/dice_02.wav", "sounds/dice_03.wav"];
	}

	function getTooltip()
	{
		local ret = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 3,
				type = "text",
				text = this.getCostString()
			}
		];
		return ret;
	}

	function isHidden()
	{
		local acc = this.getContainer().getActor().getItems().getItemAtSlot(this.Const.ItemSlot.Accessory);

		if (acc == null)
		{
			return false;
		}

		return true;
	}

	function isUsable()
	{
		if (!this.skill.isUsable())
		{
			return false;
		}

		return true;
	}

	function onUpdate(_properties)
	{
		this.m.IsHidden = this.isHidden();
	}

	function getHitchance(_targetEntity)
	{
		local tameDefault = this.Const.Companions.TameChance.Default / 10.0;
		local tameBeastmaster = this.Const.Companions.TameChance.Beastmaster / 10.0;
		local chance = this.getContainer().getActor().getSkills().hasSkill("background.companions_beastmaster") ? (1.0 - _targetEntity.getHitpointsPct()) * tameBeastmaster : (1.0 - _targetEntity.getHitpointsPct()) * tameDefault;

		chance *= ("AC" in ::getroottable() && "getTameChanceMult" in ::AC) ? ::AC.getTameChanceMult() : (("TameChanceMult" in this.Const.Companions) ? this.Const.Companions.TameChanceMult : 1.0);

		if (_targetEntity.getCurrentProperties().IsRooted)
		{
			chance *= 1.25;
		}

		return chance;
	}

	function hasMaxTamed(type)
	{
		local matchNum = 0;
		local size = this.Tactical.getMapSize();
		for( local x = 0; x < size.X; x = ++x )
		{
			for( local y = 0; y < size.Y; y = ++y )
			{
				local tile = this.Tactical.getTileSquare(x, y);
				if (tile.IsContainingItems)
				{
					foreach( item in tile.Items )
					{
						if (item != null && item.getItemType() == this.Const.Items.ItemType.Accessory && "setType" in item)
						{
							if (type == this.Const.Companions.TypeList.Unhold || type == this.Const.Companions.TypeList.UnholdArmor)
							{
								if (item.getType() == this.Const.Companions.TypeList.Unhold || item.getType() == this.Const.Companions.TypeList.UnholdArmor)
									++matchNum;
							}
							else
							{
								if (item.getType() == type)
									++matchNum;
							}
						}
					}
				}
			}
		}

		local stash = this.World.Assets.getStash().getItems();
		foreach(item in stash)
		{
			if (item != null && item.getItemType() == this.Const.Items.ItemType.Accessory && "setType" in item)
			{
				if (type == this.Const.Companions.TypeList.Unhold || type == this.Const.Companions.TypeList.UnholdArmor)
				{
					if (item.getType() == this.Const.Companions.TypeList.Unhold || item.getType() == this.Const.Companions.TypeList.UnholdArmor)
						++matchNum;
				}
				else
				{
					if (item.getType() == type)
						++matchNum;
				}
			}
		}

		local brothers = this.World.getPlayerRoster().getAll();
		foreach(bro in brothers)
		{
			local acc = bro.getItems().getItemAtSlot(this.Const.ItemSlot.Accessory);
			if (acc != null && "setType" in acc)
			{
				if (type == this.Const.Companions.TypeList.Unhold || type == this.Const.Companions.TypeList.UnholdArmor)
				{
					if (acc.getType() == this.Const.Companions.TypeList.Unhold || acc.getType() == this.Const.Companions.TypeList.UnholdArmor)
						++matchNum;
				}
				else
				{
					if (acc.getType() == type)
						++matchNum;
				}
			}
		}

		if (matchNum >= this.Const.Companions.Library[type].MaxPerCompany)
		{
			return true;
		}

		return false;
	}

	// A nachzerer that has swallowed someone must not be tamable. Taming ends the
	// beast without going through onDeath -> onAfterDeath, which is the only place
	// a swallowed actor is put back on the map, so the victim would be stranded
	// off-map and flagged Devoured forever. Kill it the normal way to get them back.
	function hasSwallowedSomeone(_target)
	{
		// onVerifyTarget runs for every tile the cursor crosses, and a tile can hold
		// a non-actor entity. getSkills() is defined on actor, not on the entity
		// base, so calling it unguarded throws "the index 'getSkills' does not
		// exist" just from hovering the skill over scenery.
		if (!this.isKindOf(_target, "actor"))
		{
			return false;
		}

		local skills = _target.getSkills();

		if (skills == null)
		{
			return false;
		}

		local swallow = skills.getSkillByID("actives.swallow_whole");
		return swallow != null && swallow.getSwallowedEntity() != null;
	}

	// Diagnostic for "invalid target" reports. onVerifyTarget runs on every hover,
	// so log only when the reason changes -- otherwise a single mouse sweep buries
	// log.html. Set Const.Companions.DebugTame to false to silence.
	function acReject(_reason, _target)
	{
		if (!("DebugTame" in this.Const.Companions) || !this.Const.Companions.DebugTame)
		{
			return false;
		}

		local name = "?";
		local type = "?";

		if (_target != null)
		{
			try { name = _target.getName(); } catch (e) { name = "<no name>"; }
			try { type = _target.getType().tostring(); } catch (e) { type = "<no type>"; }
		}

		local line = _reason + " | name=" + name + " type=" + type;

		if (line != this.m.acLastReject)
		{
			this.m.acLastReject = line;
			this.logInfo("mod_AC tame reject: " + line);
		}

		return false;
	}

	function onVerifyTarget(_originTile, _targetTile)
	{
		if (_targetTile.IsEmpty)
		{
			return false;
		}

		local target = _targetTile.getEntity();

		if (target == null)
		{
			return false;
		}
		// Only actors are tamable, and only actors carry getType/getSkills -- those
		// live on actor while isAlive/getFlags live on the entity base. Reject
		// non-actors here, before anything downstream reaches an actor-only
		// accessor. Must be isKindOf, NOT ("getSkills" in target): BB's table
		// inheritance resolves method *calls* through the super chain but `in`
		// only sees a table's own slots, so the `in` form is false even for real
		// actors and rejects every target.
		if (!this.isKindOf(target, "actor"))
		{
			return this.acReject("not an actor", target);
		}
		if (!target.isAlive())
		{
			return this.acReject("not alive", target);
		}
		if (target.getFlags().has("taming_protection"))
		{
			return this.acReject("taming_protection flag already set", target);
		}
		if (this.isKindOf(target, "lindwurm_tail"))
		{
			return this.acReject("lindwurm tail", target);
		}
		if (this.hasSwallowedSomeone(target))
		{
			return this.acReject("has swallowed someone", target);
		}

		local actor = this.getContainer().getActor();

		if (actor.isAlliedWith(target))
		{
			return this.acReject("allied with user", target);
		}

		// D5: match Const.EntityType (and frenzied class), not localised getName().
		local tameType = this.Const.Companions.resolveTameType(target);

		if (tameType == null)
		{
			return this.acReject("resolveTameType returned null", target);
		}
		if (this.hasMaxTamed(tameType))
		{
			return this.acReject("already at MaxPerCompany for type " + tameType, target);
		}

		local ok = this.skill.onVerifyTarget(_originTile, _targetTile);

		if (!ok)
		{
			return this.acReject("base skill.onVerifyTarget said no (range/LOS/AP)", target);
		}

		return true;
	}

	function onUse(_user, _targetTile)
	{
		local tameDefault = this.Const.Companions.TameChance.Default;
		local tameBeastmaster = this.Const.Companions.TameChance.Beastmaster;
		local actor = this.getContainer().getActor();
		local target = _targetTile.getEntity();

		// Belt and braces: onVerifyTarget already rejects these, but the outcome
		// here is unrecoverable, so never let the success branch run on a target
		// that is holding one of ours.
		if (target == null || this.hasSwallowedSomeone(target))
		{
			return false;
		}

		local pct = ("getTameChancePct" in this) ? this.getTameChancePct(target) : this.getHitchance(target);
		pct = this.Math.minf(100.0, this.Math.maxf(0.0, pct));
		local chance = pct * 10.0;
		local chanceText = "（成功率 " + this.Math.round(pct) + "%）";

		if (this.Math.rand(1, 1000) <= chance)
		{
			this.Tactical.EventLog.logEx(this.Const.UI.getColorizedEntityName(actor) + " 成功驯服了 " + this.Const.UI.getColorizedEntityName(target) + chanceText);
			local loot = this.new("scripts/items/accessory/wardog_item");
			local tameType = this.Const.Companions.resolveTameType(target);
			if (tameType == null)
			{
				return false;
			}
			loot.setType(tameType);

			local ET = target.getType();
			local ETC = this.Const.EntityType;

			if (ET == ETC.Unhold)
			{
				loot.setVariant(2);
			}
			else if (ET == ETC.UnholdFrost)
			{
				loot.setVariant(1);
			}
			else if (ET == ETC.UnholdBog)
			{
				loot.setVariant(3);
			}
			else if (ET == ETC.BarbarianUnhold)
			{
				loot.setVariant(4);
			}
			else if (ET == ETC.BarbarianUnholdFrost)
			{
				loot.setVariant(5);
			}

			loot.m.Wounds = this.Math.floor((1.0 - target.getHitpointsPct()) * 100.0);
			loot.updateCompanion();
			actor.getItems().equip(loot);

			local unleash = this.getContainer().getActor().getSkills().getSkillByID("actives.unleash_companion");
			if (unleash != null)
			{
				unleash.m.IsUsed = true;
				unleash.m.IsHidden = unleash.isUsed();
			}

			if (target.m.WorldTroop != null && ("Party" in target.m.WorldTroop) && target.m.WorldTroop.Party != null && !target.m.WorldTroop.Party.isNull())
			{
				target.m.WorldTroop.Party.removeTroop(target.m.WorldTroop);
			}

			if (this.isKindOf(target, "lindwurm") && target.m.Tail != null && !target.m.Tail.isNull() && target.m.Tail.isAlive())
			{
//				target.m.Tail.m.IsTurnDone = true;
				target.m.Tail.m.IsDying = true;
				target.m.Tail.m.IsAlive = false;
				target.m.Tail.removeFromMap();
				target.m.Tail = null;
			}

//			target.m.IsTurnDone = true;
			target.m.IsDying = true;
			target.m.IsAlive = false;
			target.removeFromMap();
//			target.die();
		}
		else
		{
			this.Tactical.EventLog.logEx(this.Const.UI.getColorizedEntityName(actor) + " 未能驯服 " + this.Const.UI.getColorizedEntityName(target) + chanceText);
			this.spawnIcon("status_effect_111", _targetTile);
		}

		this.m.IsHidden = this.isHidden();
		return true;
	}
});
