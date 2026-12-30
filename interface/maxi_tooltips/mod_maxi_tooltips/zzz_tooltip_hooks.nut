::ModMaxiTooltips.ModHook.hook("scripts/entity/tactical/actor", function(q) {

	q.getTooltip = @(__original) function( _targetedWithSkill = null )
	{
        return ::ModMaxiTooltips.TacticalTooltip.actorTooltipHook(this, _targetedWithSkill);
	}

});

::ModMaxiTooltips.ModHook.hook("scripts/entity/tactical/player", function(q) {

	q.getTooltip = @(__original) function( _targetedWithSkill = null )
	{
        return ::ModMaxiTooltips.TacticalTooltip.actorTooltipHook(this, _targetedWithSkill);
	}

});


::ModMaxiTooltips.ModHook.hook("scripts/ui/screens/tooltip/tooltip_events", function(q) {

	// A queued map hover can arrive after the world state has been disposed.
	q.strategic_queryTileTooltipData = @(__original) function(...) {
		if (!("State" in ::World) || ::World.State == null || ::MSU.isNull(::World.State))
			return null;
		vargv.insert(0, this);
		return __original.acall(vargv);
	}

	q.general_queryUIPerkTooltipData = @(__original) function( _entityId, _perkId ) {
		local perk = this.Const.Perks.findById(_perkId);

		if (perk == null) {
			local entity = this.Tactical.getEntityByID(_entityId);
			if (entity != null) {
				local perkSkill = entity.getSkills().getSkillByID(_perkId);
				if (perkSkill != null) {
					return [
						{
							id = 1,
							type = "title",
							text = perkSkill.m.Name
						},
						{
							id = 2,
							type = "description",
							text = perkSkill.m.Description
						}
					];
				}
			}
		}

		return __original( _entityId, _perkId )
	}

	q.general_queryUIElementTooltipData = @(__original) function( _entityId, _elementId, _elementOwner ) {
		local result = __original( _entityId, _elementId, _elementOwner );

		if (result == null || result.len() == 0) {
			local entity = this.Tactical.getEntityByID(_entityId);
			if (entity != null) {
				local skill = entity.getSkills().getSkillByID(_elementId);
				if (skill != null && skill.isType(this.Const.SkillType.Perk)) {
					return [
						{
							id = 1,
							type = "title",
							text = skill.m.Name
						},
						{
							id = 2,
							type = "description",
							text = skill.m.Description
						}
					];
				}
			}
		}

		return result;
	}
});
