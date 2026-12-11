// 3-day world & tactical debuff applied when a brother tames a wild beast (identical stats to Necromancer's "驯化亡灵"):
// -50% to all 8 core attributes and -3 Action Points for 3 days.
// Persisted via actor.m.Flags ("AC_TamingBeastDays") with IsSerialized = false for 100% save stream safety.
this.ac_taming_beast_effect <- ::inherit("scripts/skills/skill", {
	m = {
		Days = 3
	},
	function create()
	{
		this.m.ID = "effects.ac_taming_beast";
		this.m.Name = "驯化野兽";
		this.m.Icon = "skills/tame_ac.png";
		this.m.IconMini = "status_effect_54_mini";
		this.m.Overlay = "status_effect_54";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Trait + 10;
		this.m.IsActive = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsStacking = false;
		this.m.IsSerialized = false;
	}

	function getDescription()
	{
		return "强行压制并驯服野兽极大损耗了这名兄弟的心神与体力，需数日方可平复。";
	}

	function getDays()
	{
		try
		{
			local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
			if (actor != null && !::MSU.isNull(actor))
			{
				local d = actor.getFlags().getAsInt("AC_TamingBeastDays");
				if (d > 0)
					return d;
			}
		}
		catch (e)
		{
		}
		return this.m.Days;
	}

	function setDays( _days )
	{
		this.m.Days = _days;
		try
		{
			local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
			if (actor != null && !::MSU.isNull(actor))
				actor.getFlags().set("AC_TamingBeastDays", _days);
		}
		catch (e)
		{
		}
	}

	function getTooltip()
	{
		local days = this.getDays();
		local timeText = days <= 1 ? "明天就会消退。" : ("将在 " + days + " 天后消退。");
		return [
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
				id = 10,
				type = "text",
				icon = "ui/icons/special.png",
				text = ::MSU.Text.colorNegative("-50%") + " 全属性（生命值、疲劳值上限、决心、主动值、近战技能、远程技能、近战防御、远程防御）"
			},
			{
				id = 11,
				type = "text",
				icon = "ui/icons/action_points.png",
				text = ::MSU.Text.colorNegative("-3") + " 行动点"
			},
			{
				id = 12,
				type = "hint",
				icon = "ui/icons/days_wounded.png",
				text = timeText
			}
		];
	}

	function onUpdate( _properties )
	{
		_properties.HitpointsMult *= 0.5;
		_properties.StaminaMult *= 0.5;
		_properties.BraveryMult *= 0.5;
		_properties.InitiativeMult *= 0.5;
		_properties.MeleeSkillMult *= 0.5;
		_properties.RangedSkillMult *= 0.5;
		_properties.MeleeDefenseMult *= 0.5;
		_properties.RangedDefenseMult *= 0.5;
		_properties.ActionPoints -= 3;
	}

	function onNewDay()
	{
		local next = ::Math.max(0, this.getDays() - 1);
		this.setDays(next);
		if (next <= 0)
			this.removeSelf();
	}
});
