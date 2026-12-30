local getThresholdForInjury = function( _script )
{
	foreach (entry in ::Const.Injury.All)
	{
		if (entry.Script == _script)
			return entry.Threshold * 100;
	}
}


::ModMaxiTooltips.NestedTooltips <- {
	Tooltips = {
		Concept = {}
	},
	AutoConcepts = [
		"character-stats.ActionPoints",
		"character-stats.Hitpoints",
		"character-stats.Morale",
		"character-stats.Fatigue",
		"character-stats.MaximumFatigue",
		"character-stats.ArmorHead",
		"character-stats.ArmorBody",
		"character-stats.MeleeSkill",
		"character-stats.RangeSkill",
		"character-stats.MeleeDefense",
		"character-stats.RangeDefense",
		"character-stats.SightDistance",
		"character-stats.RegularDamage",
		"character-stats.CrushingDamage",
		"character-stats.ChanceToHitHead",
		"character-stats.Initiative",
		"character-stats.Bravery",
		"character-stats.Talent",
		"character-stats.SightDistance"

		"character-screen.left-panel-header-module.Experience",
		"character-screen.left-panel-header-module.Level",

		"assets.BusinessReputation",
		"assets.MoralReputation"
	],

	// The same script can represent multiple independent talents and effects.
	// Keep the tactical owner and exact ID together in the primary link key,
	// so a class-only cached prototype is never used for these entries.
	function liveSkillKey( obj, extra )
	{
		if (extra==null || extra.find("entityId:")!=0 || obj==null || ::MSU.isNull(obj)) return null;
		local id=obj.getID(), token=::split(extra,",")[0].slice(9);
		if (id==null || id=="" || token=="" || token=="default" || token=="null") return null;
		if (id.find(",")!=null || id.find("]")!=null || id.find("+")!=null) return null;
		return "LiveSkill+"+token+"_"+id;
	}

	function liveSkillTooltip( data )
	{
		if (!("ExtraData" in data) || typeof data.ExtraData!="string" || data.ExtraData=="") return null;
		local chunks=::split(data.ExtraData,",");
		if (chunks.len()==0) return null;
		local key=chunks[0], cut=key.find("_");
		if (cut==null || cut==0 || cut==key.len()-1) return null;
		local actor=null;
		try { actor=::Tactical.getEntityByID(key.slice(0,cut).tointeger()); } catch(stale) { return null; }
		if (actor==null || ::MSU.isNull(actor) || !actor.isPlacedOnMap()) return null;
		local id=key.slice(cut+1), sc=actor.getSkills(), sk=sc.getSkillByID(id);
		if (sk==null || ::MSU.isNull(sk) || sk.isGarbage() || sk.getID()!=id || !::MSU.isEqual(sk.getContainer(),sc)) return null;
		local rows=null;
		try { rows=sk.__MSU_getNestedTooltipSafe(); } catch(noNested) { rows=null; }
		rows=typeof rows=="array"?clone rows:[];
		local title=false, body=false;
		foreach(r in rows)
		{
			if (!("type" in r) || !("text" in r) || r.text==null || r.text=="") continue;
			if (r.type=="title") title=true;
			else if (r.type=="description" || r.type=="text" && r.text.find("剩余 ")!=0) body=true;
		}
		if (!title)
		{
			local name=sk.getName();
			if (name!=null && name!="") rows.insert(0,{id=1,type="title",text=name});
		}
		if (!body)
		{
			local desc=null;
			try { desc=sk.getDescription(); } catch(noDescription) { desc=sk.m.Description; }
			if (desc!=null && desc!="") rows.insert(rows.len()>0?1:0,{id=2,type="description",text=desc});
		}
		if (rows.len()==0) return null;
		rows.insert(0,{contentType="skill"});
		return rows;
	}

	function getNestedPerkName( _obj, _extraData = null )
	{
		local perkDef = ::Const.Perks.findById(_obj.getID());
		local live=perkDef==null ? this.liveSkillKey(_obj,_extraData) : null;
		local prefix = perkDef != null ? "Perk" : "Skill";
		local extra = _extraData == null ? "" : "," + _extraData;
		if (prefix == "Skill" && _obj.getID() != "")
			extra += ",skillId:" + _obj.getID();
		if (live!=null) return format("[%s|%s]",_obj.getName(),live);
		return format("[%s|%s+%s%s]", perkDef != null ? perkDef.Name : _obj.m.Name, prefix, _obj.ClassName, extra);
	}

	function getNestedPerkImage( _obj, _extraData = null )
	{
		local perkDef = ::Const.Perks.findById(_obj.getID());
		local live=perkDef==null ? this.liveSkillKey(_obj,_extraData) : null;
		local prefix = perkDef != null ? "Perk" : "Skill";
		local extra = _extraData == null ? "" : "," + _extraData;
		if (prefix == "Skill" && _obj.getID() != "")
			extra += ",skillId:" + _obj.getID();
		if (live!=null) return format("[Img/gfx/%s|%s,cssClass:maxi-tt-grid-icon]",_obj.getIcon(),live);
		return format("[Img/gfx/%s|%s+%s%s,cssClass:maxi-tt-grid-icon]", perkDef != null ? perkDef.Icon : _obj.getIcon(), prefix, _obj.ClassName, extra);
	}

	function getNestedSkillName( _obj, _extraData = null, _getName = false )
	{
		// We use `.m.Name` instead of `getName()` because some skills (e.g. status effects)
		// modify the name during getName() e.g. to add info about the number of stacks
		local extra = _extraData == null ? "" : "," + _extraData;
		if (_obj.getID() != "")
			extra += ",skillId:" + _obj.getID();
		local live=this.liveSkillKey(_obj,_extraData);
		if (live!=null) return format("[%s|%s]",_getName?_obj.getName():_obj.m.Name,live);
		return format("[%s|Skill+%s%s]", _getName ? _obj.getName() : _obj.m.Name, _obj.ClassName, extra);
	}

	function getNestedSkillImage( _obj, _extraData = null, _checkUsability = false )
	{
		local icon = !_checkUsability || _obj.isUsable() && _obj.isAffordable() ? _obj.getIconColored() : _obj.getIconDisabled();
		local extra = _extraData == null ? "" : "," + _extraData;
		if (_obj.getID() != "")
			extra += ",skillId:" + _obj.getID();
		local live=this.liveSkillKey(_obj,_extraData);
		if (live!=null) return format("[Img/gfx/%s|%s,cssClass:maxi-tt-grid-icon]",icon,live);
		return format("[Img/gfx/%s|Skill+%s%s,cssClass:maxi-tt-grid-icon]", icon, _obj.ClassName, extra);
	}

	function getNestedItemName( _obj, _extraData = null )
	{
		return format("[%s|Item+%s%s]", _obj.getName(), _obj.ClassName, _extraData == null ? "" : "," + _extraData);
	}

	function getNestedItemImage( _obj, _extraData = null )
	{
		return format("[Img/gfx/%s|Item+%s%s]", _obj.getIcon(), _obj.ClassName, _extraData == null ? "" : "," + _extraData);
	}

	function getNestedEntityImage( _obj, _extraData = null )
	{
		return format("[Img/gfx/ui/orientation/%s.png|Entity+%i]", _obj.getOverlayImage(), _obj.getID(), _extraData == null ? "" : "," + _extraData);
	}

	function getNestedEntityName( _obj, _extraData = null )
	{
		return format("[%s|Entity+%i]", _obj.getName(), _obj.getID(), _extraData == null ? "" : "," + _extraData);
	}
}

::ModMaxiTooltips.QueueBucket.FirstWorldInit.push(function() {
	foreach (concept in ::ModMaxiTooltips.NestedTooltips.AutoConcepts)
	{
		local desc = ::TooltipScreen.m.TooltipEvents.general_queryUIElementTooltipData(::MSU.getDummyPlayer().getID(), concept, null);
		::ModMaxiTooltips.NestedTooltips.Tooltips.Concept[split(concept, ".").top()] <- ::MSU.Class.CustomTooltip(@(data) desc);
	}

	::MSU.Table.merge(::ModMaxiTooltips.NestedTooltips.Tooltips.Concept, {
		// Base game concepts
		Disabled = ::MSU.Class.BasicTooltip("无法行动", ::ModMaxiTooltips.Mod.Tooltips.parseString("一名处于‘无法行动’状态的角色不能执行任何动作，并会跳过自己的 [回合|Concept.Turn]。\n\n能够导致角色陷入‘无法行动’状态的 [效果|Concept.StatusEffect] 包括 [眩晕|Skill+stunned_effect] 和 [睡眠。|Skill+sleeping_effect]")),
		Rooted = ::MSU.Class.BasicTooltip("束缚", ::ModMaxiTooltips.Mod.Tooltips.parseString("一名被定身的角色会被固定在原地，无法移动，也无法被外力移出当前位置。\n\n能够导致角色陷入定身状态的 [效果，|Concept.StatusEffect] 包括 [陷入网中|Skill+net_effect] 和 [陷入蛛网中。|Skill+web_effect]")),
		Wait = ::MSU.Class.BasicTooltip("等待", ::ModMaxiTooltips.Mod.Tooltips.parseString(format("如果你在当前 [轮次|Concept.Round] 的 [行动顺序|Concept.Turn] 中不是最后一个角色，你可以使用‘等待’动作。 这会将你移至当前 [行动顺序|Concept.Turn] 的末尾，使你能在本 [轮次|Concept.Round] 结束前再次行动。\n\n每 [回合|Concept.Turn] 你只能使用一次‘等待’动作。%s", ::Const.CharacterProperties.InitiativeAfterWaitMult == 1.0 ? "" : "\n\n使用‘等待’动作后，你在下一个 [轮次|Concept.Round] 中的 [行动顺序|Concept.Turn] 将根据 " + ::MSU.Text.colorizeMult(::Const.CharacterProperties.InitiativeAfterWaitMult) + " " + (::Const.CharacterProperties.InitiativeAfterWaitMult > 1.0 ? "more" : "less") + " [主动值。|Concept.Initiative]"))),
		Perk = ::MSU.Class.BasicTooltip("特技", ::ModMaxiTooltips.Mod.Tooltips.parseString("随着角色升级，他们会获得可用于解锁强力特性的特技点数。特技点数可为角色提供永久性增益，或解锁新的技能以供使用 。角色当前的 [特技层级|Concept.PerkTier] 便会提升1级")),
		StatusEffect = ::MSU.Class.BasicTooltip("状态效果", ::ModMaxiTooltips.Mod.Tooltips.parseString("状态效果是对角色施加的正面或负面效果，大多数为临时性。状态效果可产生多种影响，从提升或降低 [属性|Concept.CharacterAttribute] ，以及解锁新能力等。")),
		Injury = ::MSU.Class.BasicTooltip("伤势", ::ModMaxiTooltips.Mod.Tooltips.parseString("如果在战斗中对 [生命值|Concept.Hitpoints] 造成足够高的伤害，角色就可能会受伤。伤势是一种 [状态效果|Concept.StatusEffect] 会带来各种负面效果。\n\n战斗中所受的伤势属于 [临时伤，|Concept.InjuryTemporary] 会随时间自然痊愈。此类伤病也可在神庙中接受治疗，以加快恢复速度。\n\n如果角色在战斗中被击杀，有一定几率不会真正死亡，而是被击倒，并在战后幸存下来，但会留下一处 [永久伤|Concept.InjuryPermanent]"))
		InjuryTemporary = ::MSU.Class.BasicTooltip("临时伤", ::ModMaxiTooltips.Mod.Tooltips.parseString("临时伤是在战斗中，当角色所受的 [生命值|Concept.Hitpoints] 伤害超过伤害阈值时获得的。这些伤势会随时间自然痊愈，但也可在神庙中接受治疗以加快恢复速度。"))
		InjuryPermanent = ::MSU.Class.BasicTooltip("永久伤", ::ModMaxiTooltips.Mod.Tooltips.parseString("永久伤是在角色于战斗中被‘击倒’而非直接杀死时所遭受的。这些伤势及其带来的负面效果将永久存在。")),
		InjuryThreshold = ::MSU.Class.BasicTooltip("出伤阈值", ::ModMaxiTooltips.Mod.Tooltips.parseString("如果角色所受的 [生命值|Concept.Hitpoints] 伤害达到 " + ::MSU.Text.colorNegative(::Const.Combat.InjuryMinDamage) + " 并且超过其当前 [生命值|Concept.Hitpoints] 的一定百分比，则会遭受一处 [临时伤。|Concept.InjuryTemporary] 该百分比可能受到攻击者或目标自身某些 [特技|Concept.Perk] 或特质的影响而发生变化。\n\n某些 [临时伤|Concept.InjuryTemporary] 只有在伤害占比达到特定阈值后才能触发， 且越严重的 [临时伤|Concept.InjuryTemporary] 所需的比例越高。\n\n例如， [手臂割伤|Skill+cut_arm_injury] 是 " + ::MSU.Text.colorNegative(getThresholdForInjury("injury/cut_arm_injury") + "%") + " 而 [手掌撕裂|Skill+split_hand_injury] 是 " + ::MSU.Text.colorNegative(getThresholdForInjury("injury/split_hand_injury") + "%") + "。")),
		PerkTier = ::MSU.Class.BasicTooltip("技能层级", ::ModMaxiTooltips.Mod.Tooltips.parseString("[特技|Concept.Perk] 分布在角色的特技树中，共分为7行，每行称为一个等级。角色必须至少投入等于该等级数减一的特性点，才能解锁该等级中的特性。")),
		StackMultiplicatively = ::MSU.Class.BasicTooltip("乘法叠加", ::ModMaxiTooltips.Mod.Tooltips.parseString("数值可以按乘法方式叠加，也可以按 [加法叠加|Concept.StackAdditively] 。乘法叠加意味着这些数值会相乘。\n\n例如，假设某项数值为100。 如果有两个技能各自将其提升40%，且采用乘法叠加，则总倍率为 1.4 × 1.4 = 1.96 倍，最终结果为 100 × 1.96 = 196。 如果有两个技能各自将其降低40%，并采用乘法叠加，则总倍率为 (1.0 − 0.4) × (1.0 − 0.4) = 0.6 × 0.6 = 0.36 倍，最终结果为 100 × 0.36 = 36。\n\n通常情况下， [加法叠加|Concept.StackAdditively] 在减少数值或基数较小时效果更强，而乘法叠加在提升数值或基数较大时效果更强。")),
		StackAdditively = ::MSU.Class.BasicTooltip("加法叠加", ::ModMaxiTooltips.Mod.Tooltips.parseString("数值可以按 [乘法叠加|Concept.StackMultiplicatively] 计算，也可以按加法方式叠加。加法叠加意味着这些数值会直接相加。\n\n例如，假设某项数值为100。如果有两个技能各自将其提升40%，且采用加法叠加，则总倍率为 1.0 + 0.4 + 0.4 = 1.8 倍，最终结果为 100 × 1.8 = 180。 如果有两个技能各自将其降低40%，并采用加法叠加，则总倍率为 1.0 − 0.4 − 0.4 = 0.2 倍，最终结果为 100 × 0.2 = 20。\n\n通常情况下，加法叠加在减少数值或基数较小时效果更强，而 [乘法叠加|Concept.StackMultiplicatively] 在提升数值或基数较大时效果更强。")),
		CharacterAttribute = ::MSU.Class.BasicTooltip("角色属性", ::ModMaxiTooltips.Mod.Tooltips.parseString("战场兄弟中的角色中的角色拥有多种属性，用于描述角色在特定领域的能力或天赋。这些属性包括： [生命值|Concept.Hitpoints] [疲劳|Concept.Fatigue] [决心|Concept.Bravery] [主动值|Concept.Initiative] [近战技能|Concept.MeleeSkill] [近战防御|Concept.MeleeDefense] [远程技能|Concept.RangeSkill] 和 [远程防御|Concept.RangeDefense]\n\n当角色获得 [经验值|Concept.Experience] 并 [升级|Concept.Level] 可以提升自身属性，并解锁 [特技。|Concept.Perk]")),
		BaseAttribute = ::MSU.Class.BasicTooltip("基础属性", ::ModMaxiTooltips.Mod.Tooltips.parseString("角色的 [属性|Concept.CharacterAttribute] 可通过多种方式被修改，例如特性、特质、状态效果、装备等。 该属性的‘基础值’是指在应用上述任何修改之前原始的数值。")),
		Surrounding = ::MSU.Class.BasicTooltip("包围", ::ModMaxiTooltips.Mod.Tooltips.parseString("当一名角色处于多个敌对角色的控制区域内时，即被视为‘被包围’。在近战中攻击被包围目标的角色会获得额外的命中几率。 一些特技 [落单狗|Perk.perk_underdog] [背刺|Perk.perk_backstabber] 会与包围机制产生联动，降低或增强其效果。")),
		FatigueRecovery = ::MSU.Class.BasicTooltip("每回合疲劳恢复", ::ModMaxiTooltips.Mod.Tooltips.parseString("每回合开始时，角色的 [疲劳|Concept.Fatigue] 会恢复一定数值，这被称为疲劳恢复。 默认情况下，玩家角色的疲劳恢复值为15，而敌人则根据其类型不同，可能拥有高得多的疲劳恢复值。\n\n疲劳恢复值可能会受到 [特技|Concept.Perk] [特质|Concept.Trait] [状态效果|Concept.StatusEffect] 和 [伤势|Concept.Injury] 的影响。")),
		AOE = ::MSU.Class.BasicTooltip("范围效果", ::ModMaxiTooltips.Mod.Tooltips.parseString("范围效果AOE技能会同时作用于多个格子，而非仅限于单个格子。")),
		Fatality = ::MSU.Class.BasicTooltip("致命处决", ::ModMaxiTooltips.Mod.Tooltips.parseString("虐杀是一种特殊的死亡方式，展现出超越寻常的残酷与血腥。虐杀包括：\n- 斩首——砍下目标的头颅。\n- 开膛——剖开目标的腹部，使其内脏外溢。\n- 碎颅——将目标的头颅彻底砸成碎片。")),
		Turn = ::MSU.Class.BasicTooltip("回合", ::ModMaxiTooltips.Mod.Tooltips.parseString("战场兄弟中的战斗采用回合制。每场战斗由一系列 [轮次|Concept.Round] 组成。在每个轮次中，角色依次行动。角色在行动顺序中的位置由其 [主动值|Concept.Initiative] 相对于其他角色的高低决定。\n\n持续若干回合的 [状态效果|Concept.StatusEffect] ，其持续时间以角色开始或结束行动的次数来计算，具体取决于该 [状态效果|Concept.StatusEffect] 是在回合开始时还是结束时失效。")),
		Round = ::MSU.Class.BasicTooltip("轮次", ::ModMaxiTooltips.Mod.Tooltips.parseString("战场兄弟中的战斗采用回合制。每场战斗由一系列轮次组成。在每个轮次中，角色依次进行[回合。|Concept.Turn] 当所有角色都结束了自己的 [回合|Concept.Turn] 后，该轮次即告结束。")),
		ZoneOfControl = ::MSU.Class.BasicTooltip("控制区域", ::ModMaxiTooltips.Mod.Tooltips.parseString("大多数近战角色会对周围格子施加控制区域。当试图从敌人的控制区域中移动出去时，每个控制该区域的敌人都会发动一次免费攻击（借机攻击），直到其中一次攻击命中，或所有攻击均未命中为止。一旦有攻击命中，角色的移动将被立即取消。")),
		BagSlots = ::MSU.Class.BasicTooltip("背包栏位", ::ModMaxiTooltips.Mod.Tooltips.parseString("背包格可用于在战斗中额外携带武器或辅助物品。每个角色 " + ::new("scripts/items/item_container").getUnlockedBagSlots() + " 默认拥有，最多可拥有 " + ::Const.ItemSlotSpaces[::Const.ItemSlot.Bag] + "。"))
	});

	::ModMaxiTooltips.NestedTooltips.Tooltips.LiveSkill <- ::MSU.Class.CustomTooltip(
		@(data) ::ModMaxiTooltips.NestedTooltips.liveSkillTooltip(data));
	::ModMaxiTooltips.Mod.Tooltips.setTooltips(::ModMaxiTooltips.NestedTooltips.Tooltips);
});
