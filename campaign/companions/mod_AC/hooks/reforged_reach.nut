// ---------------------------------------------------------------------------
// Reforged compatibility: give tamed companions the "Reach" (触及距离) they
// are missing.
//
// Reforged assigns BaseProperties.Reach inside its own hooks on each vanilla
// enemy script (wolf = BeastMedium - 1, direwolf = BeastMedium, unhold =
// BeastHuge, ...). The companions of this mod are custom actors, so those
// hooks never run for them and Reach stays at 0, which means Reforged's
// rf_reach effect does nothing for them.
//
// This file mirrors Reforged's values for every companion. It runs after
// applyCompanionScaling() (the point where the companion's final base stats
// are written) and also keeps the nachzehrer's reach in sync with its size.
// ---------------------------------------------------------------------------

::AC.applyCompanionReach <- function( _actor, _key )
{
	if (!::Hooks.hasMod("mod_reforged"))
	{
		return;
	}

	local defaults = ::Reforged.Reach.Default;
	local reach = 0;
	local affected = true;

	switch (_key)
	{
		case "wardog":
		case "warhound":
		case "warwolf":
			// Reforged: warhound.nut / wardog.nut / warwolf.nut
			reach = defaults.BeastMedium - 1;
			break;

		case "direwolf":
			// Reforged: direwolf.nut
			reach = defaults.BeastMedium;
			break;

		case "hyena":
			// Reforged: hyena.nut
			reach = defaults.BeastMedium - 1;
			break;

		case "spider":
			// Reforged: spider.nut
			reach = defaults.BeastSmall;
			break;

		case "snake":
			// Reforged: serpent.nut
			reach = defaults.BeastLarge;
			break;

		case "nacho":
		{
			// Reforged: ghoul.nut, where reach grows together with the body.
			local size = ::Math.min(3, ::Math.max(1, _actor.m.Size));
			if (size == 1)
			{
				reach = defaults.BeastSmall + 1;
			}
			else if (size == 2)
			{
				reach = defaults.BeastMedium + 1;
			}
			else
			{
				reach = defaults.BeastLarge + 1;
			}
			break;
		}

		case "alp":
			// Reforged: alp.nut keeps alps out of the reach system entirely.
			reach = 0;
			affected = false;
			break;

		case "unhold":
			// Reforged: unhold.nut
			reach = defaults.BeastHuge;
			break;

		case "schrat":
			// Reforged: schrat.nut
			reach = defaults.BeastLarge + 1;
			break;

		case "noodle":
			// Reforged: lindwurm.nut
			reach = defaults.BeastGargantuan;
			break;

		case "noodle_tail":
			// Reforged: lindwurm_tail.nut
			reach = defaults.BeastHuge;
			break;

		default:
			return;
	}

	_actor.m.BaseProperties.Reach = reach;
	_actor.m.BaseProperties.IsAffectedByReach = affected;

	// applyCompanionScaling() normally makes CurrentProperties point at
	// BaseProperties, but keep both in sync in case another mod changed that.
	if (_actor.m.CurrentProperties != null)
	{
		_actor.m.CurrentProperties.Reach = reach;
		_actor.m.CurrentProperties.IsAffectedByReach = affected;
	}

	// Reforged adds this hidden effect to every actor through its hookTree on
	// actor.onInit. Add it only if it somehow isn't there, so the reach value
	// really turns into the melee-skill modifier.
	if (!_actor.getSkills().hasSkill("special.rf_reach"))
	{
		_actor.getSkills().add(::new("scripts/skills/special/rf_reach"));
	}
};

// --- Companion scripts ------------------------------------------------------
// The frenzied direwolf/hyena inherit applyCompanionScaling() from their base
// script, so they are covered by the direwolf/hyena hooks below.

::AC.HooksMod.hook("scripts/companions/types/companions_wardog", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "wardog");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_warhound", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "warhound");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_warwolf", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "warwolf");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_direwolf", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "direwolf");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_hyena", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "hyena");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_spider", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "spider");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_snake", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "snake");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_nacho", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "nacho");
	};

	// The companion can still grow while feasting, so update its reach then.
	q.grow = @(__original) function( _instant = false )
	{
		__original(_instant);
		::AC.applyCompanionReach(this, "nacho");
		this.m.Skills.update();
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_alp", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "alp");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_unhold", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "unhold");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_schrat", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "schrat");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_noodle", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "noodle");
	};
});

::AC.HooksMod.hook("scripts/companions/types/companions_noodle_tail", function(q)
{
	q.applyCompanionScaling = @(__original) function()
	{
		__original();
		::AC.applyCompanionReach(this, "noodle_tail");
	};
});
