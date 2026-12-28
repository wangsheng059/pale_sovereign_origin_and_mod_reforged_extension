// ============================================================================
//  HSC Captive Item / 被俘的奴隶（Captive）
//  作为可出售的“货物”放在仓库里；双击（或右键使用）可招募为兄弟。
//  文本在 getName()/getDescription() 里按当前语言现算，切换语言立即生效。
// ============================================================================

this.hsc_captive_item <- this.inherit("scripts/items/item", {
	m = {
		HSC_Background = "",
		HSC_BackgroundName = "奴隶",
		HSC_Level = 1,
		HSC_ExtraPerkPoints = 0,
		HSC_Champion = false,
		HSC_Value = 100,
		HSC_Used = false,
		HSC_Brushes = {}
	},

	function create()
	{
		this.item.create();

		this.m.ID = "misc.hsc_captive";
		this.m.Name = "被俘的奴隶";
		this.m.Description = "一名被俘的敌人，被捆住手脚丢在马车上。可以在商店里卖掉，也可以在仓库中双击（或右键使用）将其招募为兄弟。";
		this.m.Icon = "misc/hsc_captive.png";
		this.m.SlotType = this.Const.ItemSlot.None;
		this.m.ItemType = this.Const.Items.ItemType.Usable;
		this.m.IsUsable = true;
		this.m.IsSellable = true;
		this.m.IsAllowedInBag = true;
		this.m.IsDroppedAsLoot = false;
		this.m.Value = 100;
	},

	// 由捕获流程调用，写入奴隶的全部信息
	function HSC_setup( _background, _backgroundName, _level, _extraPerkPoints, _champion, _brushes, _value )
	{
		this.m.HSC_Background = _background == null ? "" : _background;
		this.m.HSC_BackgroundName = (_backgroundName == null || _backgroundName == "") ? "奴隶" : _backgroundName;
		this.m.HSC_Level = _level == null ? 1 : _level;
		this.m.HSC_ExtraPerkPoints = _extraPerkPoints == null ? 0 : _extraPerkPoints;
		this.m.HSC_Champion = _champion == true;
		this.m.HSC_Brushes = _brushes == null ? {} : _brushes;
		this.m.HSC_Value = _value == null ? 100 : _value;

		this.HSC_refresh();
	},

	function HSC_refresh()
	{
		this.m.Value = this.m.HSC_Value;

		// 名字与描述都由 getName()/getDescription() 现算，这里只同步一份缓存
		this.m.Name = this.HSC_buildName();
		this.m.Description = this.HSC_buildDescription();

		// v5.2：图标跟着敌人长相走
		this.m.Icon = this.HSC_pickIcon();
	},

	// 按捕获时记下的头部贴图 + 发色，挑一张对应的“俘虏头像”图标。
	// 图标由原版精灵图层（头 / 头发 / 胡子）合成，不含武器、护甲、头盔。
	function HSC_pickIcon()
	{
		local head = "";

		try
		{
			if ("head" in this.m.HSC_Brushes) head = this.m.HSC_Brushes["head"];
		}
		catch (e)
		{
			head = "";
		}

		if (head == null || head == "") return "misc/hsc_captive.png";

		local color = "";

		try
		{
			if ("hair" in this.m.HSC_Brushes)
			{
				local parts = split(this.m.HSC_Brushes["hair"], "_");

				if (parts.len() >= 2) color = parts[1];
			}
		}
		catch (e)
		{
			color = "";
		}

		try
		{
			if ("HSC_FaceIcons" in getroottable())
			{
				if (color != "" && ((head + "__" + color) in ::HSC_FaceIcons)) return "misc/hsc_faces/" + head + "__" + color + ".png";
				if (head in ::HSC_FaceIcons) return "misc/hsc_faces/" + head + ".png";
			}
		}
		catch (e)
		{
		}

		return "misc/hsc_captive.png";
	},

	function HSC_backgroundName()
	{
		if (this.HSC_isEN()) return ::HumanSlaveCapture.getBackgroundNameEN(this.m.HSC_Background);

		local name = this.m.HSC_BackgroundName;

		if (name == null || name == "") name = "奴隶";

		return name;
	},

	function HSC_buildName()
	{
		local name = this.HSC_backgroundName();
		local level = this.m.HSC_Level;

		if (level == null) level = 1;

		if (this.HSC_isEN())
		{
			return "Captive " + name + " (Level " + level + (this.m.HSC_Champion ? ", Champion" : "") + ")";
		}

		return "被俘的" + name + "（" + level + "级" + (this.m.HSC_Champion ? "，冠军" : "") + "）";
	},

	function HSC_buildDescription()
	{
		local name = this.HSC_backgroundName();
		local level = this.m.HSC_Level;

		if (level == null) level = 1;

		if (this.HSC_isEN())
		{
			local desc = "Background: " + name + "\n";
			desc += "Level: " + level + "\n";

			if (this.m.HSC_Champion) desc += "Champion: yes (keeps the Champion trait)\n";

			desc += "Estimated value: " + this.m.HSC_Value + " crowns\n\n";
			desc += "Double-click (or right-click) to recruit him into the company. He can also be sold as a slave in any shop.";

			return desc;
		}

		local desc = "背景：" + name + "\n";
		desc += "等级：" + level + "\n";

		if (this.m.HSC_Champion) desc += "冠军：是（保留冠军特质）\n";

		desc += "战力估值：" + this.m.HSC_Value + " 克朗\n\n";
		desc += "双击（或右键使用）可以将其招募为战团兄弟。也可以在商店里当作奴隶卖掉。";

		return desc;
	},

	// 安全取词：mod 主脚本不存在时回退中文
	function HSC_L( _zh, _en )
	{
		if (!("HumanSlaveCapture" in getroottable())) return _zh;
		if (::HumanSlaveCapture == null) return _zh;

		return ::HumanSlaveCapture.L(_zh, _en);
	},

	function HSC_isEN()
	{
		if (!("HumanSlaveCapture" in getroottable())) return false;
		if (::HumanSlaveCapture == null) return false;

		return ::HumanSlaveCapture.isEnglish();
	},

	function getName()
	{
		local name = this.HSC_buildName();

		this.m.Name = name;

		return name;
	},

	function getDescription()
	{
		local desc = this.HSC_buildDescription();

		this.m.Description = desc;

		return desc;
	},

	function getTooltip()
	{
		local result = [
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

		result.push({
			id = 66,
			type = "text",
			text = this.getValueString()
		});

		if (this.getIconLarge() != null)
		{
			result.push({
				id = 3,
				type = "image",
				image = this.getIconLarge(),
				isLarge = true
			});
		}
		else
		{
			result.push({
				id = 3,
				type = "image",
				image = this.getIcon()
			});
		}

		result.push({
			id = 65,
			type = "text",
			text = this.HSC_L("使用方式：在仓库中双击，或右键点击该物品，即可将其招募为兄弟。", "How to use: double-click the item in the stash, or right-click it, to recruit him into the company.")
		});

		return result;
	},

	function onUse( _actor, _item = null )
	{
		if (!("HumanSlaveCapture" in getroottable())) return false;
		if (::HumanSlaveCapture == null) return false;

		return ::HumanSlaveCapture.recruitCaptive(this);
	},

	function onSerialize( _out )
	{
		this.item.onSerialize(_out);

		_out.writeString(this.m.HSC_Background);
		_out.writeString(this.m.HSC_BackgroundName);
		_out.writeU8(this.m.HSC_Level);
		_out.writeU8(this.m.HSC_ExtraPerkPoints);
		_out.writeBool(this.m.HSC_Champion);
		_out.writeBool(this.m.HSC_Used);
		_out.writeI32(this.m.HSC_Value);
		_out.writeU8(this.m.HSC_Brushes.len());

		foreach (key, value in this.m.HSC_Brushes)
		{
			_out.writeString(key);
			_out.writeString(value);
		}
	},

	function onDeserialize( _in )
	{
		this.item.onDeserialize(_in);

		this.m.HSC_Background = _in.readString();
		this.m.HSC_BackgroundName = _in.readString();
		this.m.HSC_Level = _in.readU8();
		this.m.HSC_ExtraPerkPoints = _in.readU8();
		this.m.HSC_Champion = _in.readBool();
		this.m.HSC_Used = _in.readBool();
		this.m.HSC_Value = _in.readI32();

		local count = _in.readU8();
		this.m.HSC_Brushes = {};

		for (local i = 0; i < count; i++)
		{
			local key = _in.readString();
			local value = _in.readString();
			this.m.HSC_Brushes[key] <- value;
		}

		this.HSC_refresh();
	}
});
