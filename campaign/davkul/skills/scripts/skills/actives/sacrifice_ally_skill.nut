this.sacrifice_ally_skill <- this.inherit("scripts/skills/skill", {
	m = {
	},
	function create()
	{
		this.m.ID = "actives.sacrifice_ally";
		this.m.Name = "献祭同伴";
		this.m.Description = "以达库尔之名献祭一名受害者。";
		this.m.Icon = "skills/active_105.png";
		this.m.IconDisabled = "skills/active_105_sw.png";
		this.m.Overlay = "active_105";
		this.m.SoundOnUse = [
			"sounds/combat/dlc4/prophet_chant_03.wav",
			"sounds/combat/dlc4/prophet_chant_04.wav"
		];
		this.m.Type = this.Const.SkillType.Active;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.Delay = 250
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.IsUsingHitchance = false;
		this.m.ActionPointCost = 7;
		this.m.FatigueCost = 5;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
		this.m.Cooldown <- 2; // can use it after 2 turns at beginning of battle, otherwise every 3rd turn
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

		if (this.Tactical.isActive() && this.getContainer() != null && this.liveSacrificeActor(this.getContainer().getActor())
			&& this.getContainer().getActor().getTile().hasZoneOfControlOtherThan(this.getContainer().getActor().getAlliedFactions()))
		{
			ret.push({
				id = 5,
				type = "text",
				icon = "ui/tooltips/warning.png",
				text = "[color=" + this.Const.UI.Color.NegativeValue + "]无法使用，因为该角色正处于近战之中[/color]"
			});
		}

		return ret;
	}


	function liveSacrificeActor( actor )
	{
		return actor != null && !::MSU.isNull(actor) && actor.isAlive() && !actor.isDying() && actor.isPlacedOnMap();
	}

	function isUsable()
	{
		if (!this.Tactical.isActive() || this.getContainer() == null || !this.liveSacrificeActor(this.getContainer().getActor()))
		{
			return false;
		}

		local tile = this.getContainer().getActor().getTile();
		return this.m.Cooldown == 0 && this.skill.isUsable() && !tile.hasZoneOfControlOtherThan(this.getContainer().getActor().getAlliedFactions());
	}

	function onTurnEnd()
	{
		this.m.Cooldown = this.Math.max(0, this.m.Cooldown-1);
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		if (!this.skill.onVerifyTarget(_originTile, _targetTile))
		{
			return false;
		}

		local target = _targetTile.getEntity();

		if (!this.liveSacrificeActor(target) || target.m.Type != this.Const.EntityType.Cultist_Sacrifice) return false

		return true;
	}

	function onUse( _user, _targetTile )
	{
		if (!this.liveSacrificeActor(_user) || _targetTile == null || !_targetTile.IsOccupiedByActor) return false;
		local target = _targetTile.getEntity();
		if (!this.liveSacrificeActor(target) || target.m.Type != this.Const.EntityType.Cultist_Sacrifice
			|| !target.isAlliedWith(_user) || ::Tactical.getNavigator().isTravelling(target)) return false;
		this.m.Cooldown = 3
		if(_user.m.Type == this.Const.EntityType.Cultist_High_Priest) this.m.Cooldown = 2
		if (!_user.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer)
		{
			this.Tactical.EventLog.log(this.Const.UI.getColorizedEntityName(_user) + "以达库尔之名献祭了一名受害者！");
		}
		this.spawnIcon("perk_55", target.getTile());
		target.kill(_user, this)
        if (::Elemental.enabled() && (!::Elemental.valid(target) || !target.isAlive() || target.isDying()))
        {
            local level=_user.m.Type==::Const.EntityType.Cultist_Prophet?2:_user.m.Type==::Const.EntityType.Cultist_High_Priest?1:0;
            if (level>0 && ::Elemental.once(_user,"sacrifice",true))
            {
                foreach (i,t in ::Elemental.nearEnemies(_user,_targetTile,1))
                {
                    if (i>=level) break;
                    ::Elemental.deal(t,_user,this,7,level==2 ? ::Math.rand(6,10) : ::Math.rand(5,8),"echo",-1,false);
                }
            }
        }
		local tag = {
			User = _user,
			Skill = this
		};
		this.Time.scheduleEvent(this.TimeUnit.Virtual, 250, this.onDelayedEffect.bindenv(this), tag);

		return true;
	}

	function onDelayedEffect( _tag )
	{
		local _user = _tag.User;
		if (!this.Tactical.isActive() || !this.liveSacrificeActor(_user)) return;
		local actors = this.Tactical.Entities.getAllInstances();
		local acolytes = [], fanatics= [], defilers= [];

		foreach( i in actors )
		{
			foreach( a in i )
			{
				if (!this.liveSacrificeActor(a)) continue;
				local bg = a.isPlayerControlled() && ::isKindOf(a, "player") ? a.getBackground() : null;
				if (a.getFaction() == _user.getFaction() || bg != null && !::MSU.isNull(bg)
					&& (bg.getID() == "background.cultist" || bg.getID() == "background.converted_cultist"))
				{
					if (a.m.Type == this.Const.EntityType.Cultist_Acolyte) acolytes.push(a);
					else if (a.m.Type == this.Const.EntityType.Cultist_Fanatic) fanatics.push(a);
					else if (a.m.Type == this.Const.EntityType.Cultist_Defiler) defilers.push(a);
					a.getSkills().add(this.new("scripts/skills/effects/sacrificed_effect"));
				}
				else if (!a.isAlliedWith(_user))
				{
					local effect = this.Tactical.spawnSpriteEffect("effect_skull_03", this.createColor("#ff0000"), a.getTile(), 0, 40, 1.0, 0.25, 0, 400, 300);
					local sacEnemy = this.new("scripts/skills/effects/sacrificed_effect_enemy")
					if(_user.m.Type == this.Const.EntityType.Cultist_High_Priest){
						if (a.getItems().getItemAtSlot(this.Const.ItemSlot.Accessory) == null || a.getItems().getItemAtSlot(this.Const.ItemSlot.Accessory).getID() != "sacrificial_collar"){
							sacEnemy.m.IsHighPriest = true;
						}
					}
					a.getSkills().add(sacEnemy)
				}
			}
		}
		if (::LocalDavkul.Debug) ::LocalDavkul.log(format("Acolytes: %i  Fanatics: %i Defilers: %i", acolytes.len(), fanatics.len(), defilers.len()), "mod_cultists");

		local enlightened;
		switch(_user.m.Type){
			case this.Const.EntityType.Cultist_Preacher:
				enlightened = this.findHealthiestUnit(acolytes);
				break;
			case this.Const.EntityType.Cultist_Herald:
				enlightened = this.findHealthiestUnit(fanatics);
				if (enlightened==null) enlightened = this.findHealthiestUnit(acolytes);
				break;
			case this.Const.EntityType.Cultist_Prophet:
				fanatics.extend(defilers.filter(@(a, b) this.Math.rand(0, 100) < 10));
				enlightened = this.findHealthiestUnit(fanatics);
				if (enlightened==null) enlightened = this.findHealthiestUnit(acolytes);
				break;
			case this.Const.EntityType.Cultist_High_Priest:
				enlightened = this.findHealthiestUnit(defilers);
				if (enlightened==null) enlightened = this.findHealthiestUnit(fanatics);
				break;
			default:
			    break;
		}
		if (enlightened != null){
			if (::LocalDavkul.Debug) ::LocalDavkul.log(format("found unit to apply enlightened to"), "mod_cultists");

			enlightened.getSkills().add(this.new("scripts/skills/effects/sacrificed_effect_enlightened"))
		}
	}

	function findHealthiestUnit(_units)
	{
		if (_units == null) return null;
		local chosen = null, best = -1.0;
		foreach (unit in _units)
		{
			if (!this.liveSacrificeActor(unit)) continue;
			// Empty armor slots contribute no protection and never divide by zero.
			local score = unit.getHitpointsPct();
			foreach (part in [::Const.BodyPart.Head, ::Const.BodyPart.Body])
			{
				local cap = unit.getArmorMax(part);
				if (cap > 0) score += 0.5 * unit.getArmor(part) / cap;
			}
			if (score > best) { best = score; chosen = unit; }
		}
		return chosen;
	}
});
