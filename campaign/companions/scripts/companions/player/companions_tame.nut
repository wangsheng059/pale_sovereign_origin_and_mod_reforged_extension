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
		this.m.IsUsingHitchance = true;

		this.m.ActionPointCost = 4;
		this.m.FatigueCost = 30;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;

		this.m.Name = "驯服野兽";
		this.m.Description = "尝试驯服相邻的敌方野兽。伤势越重，越容易驯服。失败后可以重试。收服的伙伴本场不能放出。";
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
		local actor = this.getContainer().getActor();
        local dest = ::AC.Acquire.destination(actor, "tame");
        local reserve = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isChief(actor) &&
            actor.getSkills().hasSkill("perk.bgp_necro_grandmaster");
        local hint = dest == "stash" ? "保留当前棺椁，新伙伴直接进入仓库。" : dest == "equip" ? "成功后装备在饰品栏。" :
            (reserve ? "需要空饰品栏，或佩戴棺椁并留出一格仓库。" : "需要空的饰品栏。");
        ret.push({id=7, type="text", icon="ui/icons/bag.png", text=hint});
        return ret;
	}

    function isStashMode()
    {
        return ::AC.Acquire.destination(this.getContainer().getActor(), "tame") == "stash";
    }

    function isHidden()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        return !::AC.Acquire.canTame(actor) || ::AC.Acquire.destination(actor, "tame") == "";
    }

    function isUsable()
    {
        return !this.isHidden() && this.skill.isUsable();
    }

    function onUpdate(_properties)
    {
        this.m.IsHidden = this.isHidden();
    }

    function getTameChancePct(target)
    {
        return ::BGP.Tame.calcChancePct(this.getContainer().getActor(), target);
    }

    function getHitchance(target)
    {
        return ::Math.round(this.getTameChancePct(target)).tointeger();
    }

    function hasMaxTamed(type)
    {
        return ::AC.Acquire.atLimit(type);
    }

    function hasSwallowedSomeone(target)
    {
        local skill = target.getSkills().getSkillByID("actives.swallow_whole");
        return skill != null && skill.getSwallowedEntity() != null;
    }

    function acReject(reason, target)
    {
        this.m.acLastReject = reason;
        if (::Const.Companions.DebugTame)
            ::logInfo("[AC] " + reason + " (target " + (target == null ? "-" : target.getID()) + ")");
        return null;
    }

    function resolveTarget(origin, tile)
    {
        this.m.acLastReject = "";
        if (tile == null || !tile.IsOccupiedByActor) return null;
        local actor = ::AC.Acquire.actor(this.getContainer().getActor()), target = ::AC.Acquire.actor(tile.getEntity());
        if (!::AC.Acquire.eligible(actor, target, "tame") || actor.isAlliedWith(target))
            return this.acReject("不能驯服该目标", target);
        if (target.getFlags().has("taming_protection") || ::isKindOf(target, "lindwurm_tail") || this.hasSwallowedSomeone(target))
            return this.acReject("目标处于保护状态、属于龙尾或吞有活物",target);
        if (::AC.Acquire.destination(actor, "tame") == "")
            return this.acReject("没有空闲的收容位置",target);
        if (!this.skill.onVerifyTarget(origin, tile)) return null;
        local type = ::Const.Companions.resolveTameType(target, actor);
        if (type == null) return this.acReject("没有对应的伙伴，或尚未掌握亡灵法术大师",target);
        if (this.hasMaxTamed(type)) return this.acReject("战团已达到同类伙伴上限",target);
        return type;
    }

    function onVerifyTarget(origin, tile)
    {
        return this.resolveTarget(origin, tile) != null;
    }

    function onUse(actor, tile)
    {
        if (actor == null || actor.getID() != this.getContainer().getActor().getID()) return false;
        local type = this.resolveTarget(actor.getTile(), tile);
        if (type == null) return false;
        local target = tile.getEntity();
        local pct = ::Math.minf(100.0, ::Math.maxf(0.0, this.getTameChancePct(target)));
        if (::Math.rand(1,1000) > pct * 10.0)
        {
            ::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(actor) + "未能驯服" +
                ::Const.UI.getColorizedEntityName(target) + "（成功率 " + ::BGP.Tame.formatPct(pct) + "）。");
            this.spawnIcon("status_effect_111", tile);
            return true;
        }
        local result = ::AC.Acquire.commit(actor, target, type, "tame");
        this.m.IsHidden = this.isHidden();
        return result;
    }
});
