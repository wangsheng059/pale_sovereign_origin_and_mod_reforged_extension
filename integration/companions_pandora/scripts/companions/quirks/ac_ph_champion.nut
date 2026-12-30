// 冠军特质基类。具体种类见同目录 ac_ph_champion_*.nut，数据在 mod_ac_ph_compat/champions.nut。
// Old serialized IDs select the living champion appearance only.
this.ac_ph_champion <- this.inherit("scripts/skills/skill", {
	m = {
		ChampionKey = "",
		IsApplied = false
	},
	function create()
	{
		this.m.ID = "quirk.ac_ph_champion";
		this.m.Name = "蒙尘冠军";
		this.m.Description = "它仍保留昔日的冠军血脉，符合条件时可转为冠军坐骑。";
		this.m.Icon = "ui/traits/trait_icon_14.png";
		this.m.Type = this.Const.SkillType.StatusEffect;
		this.m.Order = this.Const.SkillOrder.VeryLast;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = true;
		this.m.IsSerialized = false;
	}

	function setChampion( _key )
	{
		this.m.ChampionKey = _key;
		this.m.ID = ::AC_PH_Compat.getChampionQuirkID(_key);

	}

	function getName()
	{
		return this.m.Name;
	}

	function getTooltip()
	{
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
			}
		];
	}

	function onAdded()
	{
		if (this.m.IsApplied)
			return;

		this.m.IsApplied = true;

		try
		{
			::AC_PH_Compat.applyChampion(this.getContainer().getActor(), this.m.ChampionKey);
		}
		catch (e)
		{
			::logError("mod_ac_ph_compat: 冠军加成 " + this.m.ChampionKey + " 应用失败: " + e);
		}
	}
});
