this.wolfpack_tactics <- this.inherit("scripts/skills/skill", {
	m = {
		IsSpent = false
	},
	function isMaster()
	{
		return this.getContainer().getActor().getSkills().hasSkill("trait.wolfmaster");
	}

	function isWolf()
	{
		return this.getContainer().getActor().getSkills().hasSkill("effects.wolfmaster_bonus");
	}

	function isEnabled()
	{
		if (this.m.IsSpent)
		{
			return false;
		}

		local me = this.getContainer().getActor();
		if (me.getCurrentProperties().IsRooted)
		{
			return false;
		}

		local info = this.getPartnerNameForTooltip(me), partner = info.Entity;
		if (partner == null || !partner.isAlive() || !partner.isPlacedOnMap())
		{
			return false;
		}

		if (me.getTile().getDistanceTo(partner.getTile()) != 1)
		{
			return false;
		}

		local tp = partner.getCurrentProperties();
		if (tp.IsStunned || tp.IsRooted || !tp.IsMovable || tp.IsImmuneToRotation)
		{
			return false;
		}

		return true;
	}

	function getPartnerNameForTooltip( _me )
	{
		local info = {
			Name = "",
			Entity = null
		};
		if (_me == null) return info;

		if (this.isMaster())
		{
			local items = _me.getItems();
			if (items != null)
			{
				local acc = items.getItemAtSlot(this.Const.ItemSlot.Accessory);
				if (acc != null && acc.getID() == "accessory.direwolf")
				{
					info.Name = acc.m.Name;
					if (acc.isUnleashed()) info.Entity = acc.m.Entity;
				}
			}
			return info;
		}

		if (this.isWolf())
		{
			foreach (list in this.Tactical.Entities.getAllInstances())
			{
				foreach (a in list)
				{
					if (a != null && a.isAlive() && a.getSkills().hasSkill("trait.wolfmaster"))
					{
						info.Name = a.getName();
						info.Entity = a;
						return info;
					}
				}
			}
			return info;
		}

		return info;
	}

	function create()
	{
		this.m.ID = "actives.wolfpack_tactics";
		this.m.Name = "狼群战术";
		this.m.Description = "如群狼狩猎般的不息攻势，轮番上阵。每回合一次，与你的伙伴对调位置。";
		this.m.Icon = "skills/active_wolfpack_tactics.png";
		this.m.IconDisabled = "skills/active_wolfpack_tactics_sw.png";
		this.m.Overlay = "active_wolfpack_tactics";
		this.m.SoundOnUse = [
			"sounds/combat/rotation_01.wav"
		];
		this.m.Type = this.Const.SkillType.Active;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.IsUsingHitchance = false;
		this.m.ActionPointCost = 0;
		this.m.FatigueCost = 0;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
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
			}
		];

		local me = this.getContainer().getActor();
		local partner = this.getPartnerNameForTooltip(me);
		if (partner.Name != "")
		{
			ret.push({
				id = 11,
				type = "text",
				icon = "ui/icons/special.png",
				text = "伙伴：" + partner.Name
			});
		}

		if (partner.Entity == null || !partner.Entity.isAlive() || !partner.Entity.isPlacedOnMap())
		{
			ret.push({
				id = 20,
				type = "text",
				icon = "ui/tooltips/warning.png",
				text = "伙伴需在战场上"
			});
			return ret;
		}
		else if (me.isPlacedOnMap())
		{
			if (this.m.IsSpent)
			{
				ret.push({
					id = 23,
					type = "text",
					icon = "ui/tooltips/warning.png",
					text = "本回合已使用"
				});
			}
			else
			{
				if (me.getTile().getDistanceTo(partner.Entity.getTile()) != 1)
				{
					ret.push({
						id = 21,
						type = "text",
						icon = "ui/tooltips/warning.png",
						text = "伙伴需与你相邻"
					});
				}

				if (me.getCurrentProperties().IsRooted)
				{
					ret.push({
						id = 22,
						type = "text",
						icon = "ui/tooltips/warning.png",
						text = "定身时无法使用"
					});
				}
			}
		}

		return ret;
	}

	function getCursorForTile( _tile )
	{
		return this.Const.UI.Cursor.Rotation;
	}

	function isUsable()
	{
		return this.skill.isUsable() && this.isEnabled();
	}

	function onTurnStart()
	{
		this.m.IsSpent = false;
	}

	function onCombatFinished()
	{
		this.m.IsGarbage = true;
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		if (!_targetTile.IsOccupiedByActor)
		{
			return false;
		}

		local me = this.getContainer().getActor();
		local target = _targetTile.getEntity();
		if (!target.isAlliedWith(me))
		{
			return false;
		}

		local partner = this.getPartnerNameForTooltip(me).Entity;
		if (partner == null || target.getID() != partner.getID())
		{
			return false;
		}

		return this.skill.onVerifyTarget(_originTile, _targetTile);
	}

	function onUse( _user, _targetTile )
	{
		local partner = _targetTile.getEntity();
		this.Tactical.getNavigator().switchEntities(_user, partner, null, null, 1.0);
		this.Tactical.TurnSequenceBar.moveEntityToFront(partner.getID());
		this.m.IsSpent = true;
		return true;
	}

});
