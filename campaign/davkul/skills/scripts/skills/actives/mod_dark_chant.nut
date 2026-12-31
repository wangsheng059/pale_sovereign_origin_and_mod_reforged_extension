// mod_dark_chant.nut
//
// Reforged + Hardened compatibility version.
//
// The original onDelayedEffect crashed intermittently right after the priest
// used his rally. Root cause: there is a 1000ms VirtualTime delay between
// onUse and onDelayedEffect, during which the AI may have moved/killed
// actors. The original code iterates ::Tactical.Entities.getAllInstances()
// and unconditionally calls getTile()/getMoraleState()/getSkills().add()
// on each one with no liveness checks. Hitting a dead/freed actor in
// Reforged/Hardened context throws.
//
// This version:
//   * Wraps onDelayedEffect in a try/catch so any unexpected exception is
//     logged instead of crashing the whole turn.
//   * Validates every actor before touching it: not null, isAlive, has a
//     tile placed on map.
//   * Skips entries cleanly instead of throwing.
//   * Guards the final self-rally add the same way (priest may have died
//     during the delay).

this.mod_dark_chant <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.mod_dark_chant";
		this.m.Name = "黑暗吟唱";
		this.m.Description = "";
		this.m.Icon = "ui/perks/perk_42_active.png";
		this.m.IconDisabled = "ui/perks/perk_42_active_sw.png";
		this.m.Overlay = "perk_42_active";
		this.m.SoundOnUse = [
			"sounds/combat/rally_the_troops_cultist.wav"
		];
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.Any;
		this.m.Delay = 1000;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = false;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsVisibleTileNeeded = false;
		this.m.ActionPointCost = 5;
		this.m.FatigueCost = 25;
		this.m.MinRange = 1;
		this.m.MaxRange = 5;
	}

	function isUsable()
	{
		local hasEnemyZoc = this.getContainer().getActor().getTile().hasZoneOfControlOtherThan(this.getContainer().getActor().getAlliedFactions());
		return this.skill.isUsable() && !this.getContainer().hasSkill("effects.rallied") && !hasEnemyZoc;
	}

	function onUse(_user, _targetTile)
	{
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + "用一种黑暗的语言吟唱起来！");
		local tag = {
			User = _user
		};
		::Time.scheduleEvent(::TimeUnit.Virtual, this.m.Delay, this.onDelayedEffect.bindenv(this), tag);
		return true;
	}

	// Defensive helper: is `_a` a valid, alive, on-map actor we can touch?
	function isValidActor(_a)
	{
		if (_a == null) return false;
		// MSU's isNull catches weak-table-ref-of-freed-actor; fall back to
		// `isNull` instance method if MSU isn't loaded for some reason.
		if ("MSU" in this.getroottable() && ::MSU.isNull(_a)) return false;
		try
		{
			if (!_a.isAlive()) return false;
			if (!_a.isPlacedOnMap()) return false;
			if (_a.getTile() == null) return false;
		}
		catch (_e)
		{
			return false;
		}
		return true;
	}

	function onDelayedEffect(_tag)
	{
		try
		{
			local _user = _tag.User;
			if (!this.isValidActor(_user))
			{
				if (::LocalDavkul.Debug) ::LocalDavkul.log("dark_chant: priest died during delay, aborting cleanly", "mod_cultists");
				return;
			}

			local myTile = _user.getTile();
			local bravery = ::Math.floor(_user.getCurrentProperties().getBravery() * 0.4);
			local lifted=false, victims=[];
            local actors = ::Tactical.Entities.getAllInstances();

			foreach (i in actors)
			{
				foreach (a in i)
				{
					if (!this.isValidActor(a)) continue;
					if (a.getID() == _user.getID()) continue;
					if (myTile.getDistanceTo(a.getTile()) > 5) continue;

					local isPlayerCultist = false;
					if (a.isPlayerControlled())
					{
						local aBg = null;
						try { aBg = a.getBackground(); } catch (eBg) { aBg = null; }
						if (aBg != null && !::MSU.isNull(aBg))
						{
							local aBgID = aBg.getID();
							isPlayerCultist = aBgID == "background.cultist" || aBgID == "background.converted_cultist";
						}
					}

					if ((a.getFaction() == _user.getFaction()) || isPlayerCultist)
					{
						local difficulty = bravery;
						local distance = a.getTile().getDistanceTo(myTile) * 10;
						local morale = a.getMoraleState();

						if (a.getMoraleState() == ::Const.MoraleState.Fleeing)
						{
							a.checkMorale(::Const.MoraleState.Wavering - ::Const.MoraleState.Fleeing, difficulty, ::Const.MoraleCheckType.Default, "status_effect_56");
						}
						else
						{
							a.checkMorale(1, difficulty - distance, ::Const.MoraleCheckType.Default, "status_effect_56");
						}

						// Re-check liveness: checkMorale itself can in some Reforged
						// edge cases cascade-kill an actor (e.g. via on-rally
						// triggered abilities). Guard before touching skills.
						if (!this.isValidActor(a)) continue;

						if (morale<a.getMoraleState()) lifted=true;
                        if (morale != a.getMoraleState())
						{
							a.getSkills().add(::new("scripts/skills/effects/rallied_effect"));
						}
					}
					else if (!a.isAlliedWith(_user))
					{
                        if (a.ClassName!="mod_cultist_sacrifice") victims.push(a);
						local difficulty = ::Math.round(_user.getCurrentProperties().getBravery() * 0.1 + a.getTile().getDistanceTo(myTile));
						if (::LocalDavkul.Debug) ::LocalDavkul.log(format("Difficulty of dark chant = %i", -difficulty), "mod_cultists");

						a.checkMorale(-1, ::Math.min(0, -difficulty), ::Const.MoraleCheckType.MentalAttack, "effect_skull_03");
					}
				}
			}

			// Self-rally. Priest may have died during the loop (rare but
			// possible if a riposte/curse chain triggered above) -- check.
			if (lifted && ::Elemental.enabled() && this.isValidActor(_user) && victims.len() && ::Elemental.once(_user,"chant",true))
            {
                victims.sort(function(a,b)
                {
                    local delta=myTile.getDistanceTo(a.getTile())<=>myTile.getDistanceTo(b.getTile());
                    return delta==0 ? a.getID()<=>b.getID() : delta;
                });
                foreach (a in victims) if (this.isValidActor(a))
                {
                    ::Elemental.deal(a,_user,this,7,::Math.rand(5,8),"echo",-1,false);
                    break;
                }
            }
            if (this.isValidActor(_user))
			{
				_user.getSkills().add(::new("scripts/skills/effects/rallied_effect"));
			}
		}
		catch (_e)
		{
			::logError("mod_dark_chant.onDelayedEffect: exception caught -- " + _e);
			if ("MSU" in this.getroottable())
			{
				try { ::MSU.Log.printStackTrace(); } catch (_e2) {}
			}
		}
	}

});
