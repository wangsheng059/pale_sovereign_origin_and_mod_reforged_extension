// Companion item drops on actor death (D4: hookTree, no SuperName climb)
// Necromancer -> Tome of Reanimation; spider eggs -> webknecht companion.
::AC.HooksMod.hookTree("scripts/entity/tactical/actor", function(q)
{
	q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
	{
		__original(_killer, _skill, _tile, _fatalityType);
		if ((this.m.Type == this.Const.EntityType.Necromancer || this.m.Type == this.Const.EntityType.SpiderEggs) && (_killer == null || _killer.getFaction() == this.Const.Faction.Player || _killer.getFaction() == this.Const.Faction.PlayerAnimals))
		{
			if (this.Math.rand(1, 1000) <= this.Const.Companions.TameChance.Default)
			{
				local type;
				if (this.m.Type == this.Const.EntityType.Necromancer)
				{
					type = this.Const.Companions.TypeList.TomeReanimation;
				}
				else if (this.m.Type == this.Const.EntityType.SpiderEggs)
				{
					type = this.Const.Companions.TypeList.Spider;
				}
				else
				{
					type = this.Const.Companions.TypeList.Wardog;
				}

                if (_tile != null && !::AC.Acquire.atLimit(type))
				{
					local loot = this.new("scripts/items/accessory/wardog_item");
					loot.setType(type);
					loot.updateCompanion();
					loot.drop(_tile);
				}
			}
		}
	}
});
