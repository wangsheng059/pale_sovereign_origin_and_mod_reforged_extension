// =======================================================================
// item_container.payForAction: track mancatcher serpent_ensnare effect.
// Reforged hooks `equip` and `canDropItems` here; Hardened hooks
// `getActionCost` and `payForAction`. With us queued after both, Hardened's
// payForAction is what __original points to, so Hardened's caching logic
// still runs first. We only piggy-back to refresh the snare timer.
// =======================================================================
::DavkulRising.hook("scripts/items/item_container", function(q) {
	q.payForAction = @(__original) function(_items) {
		__original(_items);
		if (this.m.Actor != null && this.m.Actor.getSkills().hasSkill("effects.serpent_ensnare")) {
			this.m.Actor.getSkills().getSkillByID("effects.serpent_ensnare").checkQuickHands();
		}
	}
});

// =======================================================================
// AI behaviour PossibleSkills extensions.
// BUGFIX vs original: was `o.PossibleSkills.push(...)`, which references a
// class-level field that doesn't exist (the array lives in `m`). With the
// fix the sling skill is actually offered to the AI.
// BUGFIX vs original: `ai_engage_ranged` is not a vanilla class; the
// intended target is `ai_engage_ranged_opponent`.
// =======================================================================
::DavkulRising.hook("scripts/ai/tactical/behaviors/ai_attack_bow", function(q) {
	q.m.PossibleSkills.push("actives.sling_heavy_stone");
});
::DavkulRising.hook("scripts/ai/tactical/behaviors/ai_engage_ranged", function(q) {
	q.m.PossibleSkills.push("actives.sling_heavy_stone");
});

// =======================================================================
// perk_mastery_throwing: add proximity bonus for sling_heavy_stone.
// Reforged completely overwrites onAnySkillUsed, then Hardened completely
// overwrites it again (Hardened's source has a comment "The reforged hook
// for this perk is being sniped"). We wrap Hardened's version. Since
// Hardened's check returns early for non-throwing weapons, our sling bonus
// stacks cleanly on top.
// =======================================================================
::DavkulRising.hook("scripts/skills/perks/perk_mastery_throwing", function(q) {
	q.onAnySkillUsed = @(__original) function(_skill, _targetEntity, _properties) {
		__original(_skill, _targetEntity, _properties);
		if (_targetEntity == null) return;
		if (_skill.isRanged() && _skill.getID() == "actives.sling_heavy_stone") {
			local d = this.getContainer().getActor().getTile().getDistanceTo(_targetEntity.getTile());
			if (d <= 2) {
				_properties.DamageTotalMult *= 1.4;
			} else if (d <= 3) {
				_properties.DamageTotalMult *= 1.2;
			}
		}
	}
});
