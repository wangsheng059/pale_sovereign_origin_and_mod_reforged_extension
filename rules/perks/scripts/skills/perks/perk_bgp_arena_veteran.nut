this.perk_bgp_arena_veteran <- ::inherit("scripts/skills/skill", {
	m = {
		DefensePerEnemy = 2
	},
	function create()
	{
		this.m.ID = "perk.bgp_arena_veteran";
		this.m.Name = ::BGP.PerkNames.ArenaVeteran;
		this.m.Description = ::BGP.PerkDescriptions.ArenaVeteran;
		this.m.Icon = "ui/perks/perk_bgp_arena_veteran.png";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
	}

	function isHidden()
	{
		return false;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (actor != null && !::MSU.isNull(actor) && !::MSU.isEqual(actor, ::MSU.getDummyPlayer()))
		{
			ret.push({ id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "免疫敌方围攻命中加成" });
			local adj = ::BGP.isInBattle() ? this.countAdjacentEnemies() : 0;
			if (adj > 0)
				ret.push({ id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = "相邻敌人 " + adj + " 名：被攻击时近战防御 " + ::MSU.Text.colorPositive("+" + (::Math.min(4,adj) * this.m.DefensePerEnemy)) });
		}
		return ret;
	}

	function countAdjacentEnemies()
	{
		local actor = this.getContainer().getActor();
		if (!::BGP.isValid(actor))
			return 0;
		local n = 0;
		local tile = actor.getTile();
		for (local i = 0; i < 6; i++)
		{
			if (!tile.hasNextTile(i))
				continue;
			local t = tile.getNextTile(i);
			if (!t.IsOccupiedByActor)
				continue;
			local e = t.getEntity();
			if (e != null && e.isAlive() && !e.isAlliedWith(actor))
				n++;
		}
		return n;
	}

	function onUpdate( _properties )
	{
		_properties.IsImmuneToSurrounding = true;
	}

	// 被攻击的那一刻按接邻敌人数量加近战防御（站位随时在变，不放在 onUpdate 里）
	function onBeingAttacked( _attacker, _skill, _properties )
	{
		_properties.MeleeDefense += this.m.DefensePerEnemy * ::Math.min(4,this.countAdjacentEnemies());
	}
});
