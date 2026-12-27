// Most combatants have no cloak. Check the actor flag before any skill lookup,
// navigator query or tile access. Always preserve the active actor's own targeting.
local function stable( unit )
{
    return unit.isAlive() && !unit.isDying() && unit.isPlacedOnMap()
        && !unit.m.IsMoving && !::Tactical.getNavigator().isTravelling(unit);
}

local function concealed( unit, other )
{
    if (!unit.m.LocalBPCloak || ::Tactical.TurnSequenceBar.isActiveEntity(unit)) return false;
    local cloak = unit.getSkills().getSkillByID("effects.bp_aug.cloak");
    return cloak != null && unit.getTile().getDistanceTo(other.getTile()) > cloak.getRevealRange();
}

::mods_hookExactClass("entity/tactical/actor", function(cls)
{
    cls.m.LocalBPCloak <- false;
    local original = cls.isAlliedWith;
    cls.isAlliedWith = function( other )
    {
        local ally = original.call(this, other);
        if (ally || other == null || ::MSU.isNull(other)) return ally;
        try
        {
            if (!this.m.LocalBPCloak && !other.m.LocalBPCloak) return ally;
            if (stable(this) && stable(other)) return concealed(this, other) || concealed(other, this);
        }
        catch (err) { return ally; }
        return ally;
    };
});
