// 捕奴背景扩展
// 给“人类奴隶捕获”（hsc_human_slave_capture）的背景推断规则加上其他 mod 的背景和若干重铸敌人的对应关系。
// 只往 ::HumanSlaveCapture.BackgroundRules 前面插规则，不改捕奴 mod 的文件；对应背景脚本不存在时该条规则不加。
//
// 1. 北境扩张：野蛮人神选者（原版类名 barbarian_champion，1.0.4 补上）、蛮王（barbarian_chosen）→ 神选者（barbarian_chosen_background）
// 2. 重铸：剑术大师、黑金字塔的盗贼剑圣 / 剑舞者 / 决斗者 → 成名剑师（rf_renowned_swordmaster_background）
// 3. 配件兄弟：驯犬师、驯兽人、野蛮人驯兽人 → 驯兽师（配件兄弟改造的驯犬师背景）
// 4. 重铸：传令官 → 冒险贵族；强盗男爵、元帅 → 统帅（背景专属特技 mod 的 bgp_commander_background，没装时退回冒险贵族，1.0.3）；击剑手 → 剑术大师；重装兵 → 侍从；重步兵 → 退役士兵
// 5. 背景专属特技 mod：执誓者敌人（oathbringer / firstborn / paladin）→ 老执誓者（bgp_old_oathtaker_background，1.0.1）
// 6. 旧俘虏修正（1.0.5）：装本 mod 新规则之前抓的俘虏，背景是按旧规则存的；读档和招募时按俘虏的敌人名字反查类名，
//    旧规则结果和新规则不同就换成新规则的背景（例如 1.0.4 之前抓的野蛮人神选者：野蛮人 → 神选者）。有自定义名字的冠军反查不到，不改。
// 7. 背景专属特技 mod：死灵法师 necromancer → 死灵法师（bgp_necromancer_background，1.0.6）；寻衅侍僧、大先知仍为佣兵

::HSC_BgExt <- {
	ID = "mod_hsc_bg_ext",
	Version = "1.0.7",
	Name = "捕奴背景扩展",
	BeastmasterBackground = "hsc_ac_beastmaster_background",
	ForceBeastmaster = false,
	AddedRules = [],
	BaseRules = [],
	NameToClass = null,
	CrusaderEntityNames = [
		"苦修僧侣",
		"圣战武僧",
		"圣教执誓者",
		"圣教猎巫人",
		"猎巫人冠军",
		"圣殿骑士",
		"圣光裁决骑士",
		"圣教牧师",
		"大审判官"
	]
};

::HSC_BgExt.HooksMod <- ::Hooks.register(::HSC_BgExt.ID, ::HSC_BgExt.Version, ::HSC_BgExt.Name);
::HSC_BgExt.HooksMod.require("hsc_human_slave_capture");

::HSC_BgExt.hasBackground <- function( _name )
{
	try
	{
		foreach (f in ::IO.enumerateFiles("scripts/skills/backgrounds/"))
		{
			if (f == "scripts/skills/backgrounds/" + _name)
				return true;
		}
	}
	catch (e)
	{
	}
	return false;
}

::HSC_BgExt.matchRules <- function( _rules, _className )
{
	foreach (rule in _rules)
	{
		if (_className.find(rule[0]) != null) return rule[1];
	}
	return null;
}

// EntityType 的键名（BarbarianChampion、RF_BanditBaron）转成类名（barbarian_champion、rf_bandit_baron）
::HSC_BgExt.toClassName <- function( _key )
{
	local out = "";
	local prev = 0;
	for (local i = 0; i < _key.len(); i++)
	{
		local c = _key[i];
		local isUpper = c >= 65 && c <= 90;
		local prevLowerOrDigit = (prev >= 97 && prev <= 122) || (prev >= 48 && prev <= 57);
		if (isUpper && prevLowerOrDigit) out += "_";
		out += (isUpper ? c + 32 : c).tochar();
		prev = c;
	}
	return out;
}

// 敌人显示名 -> 类名；同名对应多个类名时不收（避免改错）
::HSC_BgExt.getNameToClass <- function()
{
	if (this.NameToClass != null) return this.NameToClass;

	local map = {};
	local dup = {};
	try
	{
		foreach (key, value in ::Const.EntityType)
		{
			if (typeof value != "integer") continue;
			local name = null;
			try { name = ::Const.Strings.EntityName[value]; } catch (e) { name = null; }
			if (name == null || name == "") continue;
			local cls = this.toClassName(key);
			if (name in map)
			{
				if (map[name] != cls) dup[name] <- true;
			}
			else
			{
				map[name] <- cls;
			}
		}
	}
	catch (e)
	{
	}
	foreach (name, v in dup) delete map[name];

	this.NameToClass = map;
	return map;
}

// 返回修正后的背景；不需要改时原样返回
::HSC_BgExt.fixStaleBackground <- function( _background, _displayName )
{
	try
	{
		if (_background == null || _displayName == null || _displayName == "") return _background;
		if (this.AddedRules.len() == 0) return _background;

		local map = this.getNameToClass();
		if (!(_displayName in map)) return _background;

		local cls = map[_displayName];
		local newBg = this.matchRules(this.AddedRules, cls);
		if (newBg == null || newBg == _background) return _background;

		// 只改“按旧规则得出的结果”，玩家或其他 mod 改过的背景不动
		local oldBg = this.matchRules(this.BaseRules, cls);
		if (oldBg == null) oldBg = "sellsword_background";
		if (oldBg != _background) return _background;

		::logInfo("mod_hsc_bg_ext: 旧俘虏背景修正 " + _displayName + " (" + cls + "): " + _background + " -> " + newBg);
		return newBg;
	}
	catch (e)
	{
	}
	return _background;
}

// Helper for string replacement without modifying HSC core scripts.
::HSC_BgExt.replaceOnce <- function( _str, _old, _new )
{
	if (_str == null || _old == null || _old == "") return _str;
	local idx = _str.find(_old);
	if (idx == null) return _str;
	return _str.slice(0, idx) + _new + _str.slice(idx + _old.len());
}

::HSC_BgExt.isPaleCrusaderName <- function( _name )
{
	if (typeof _name != "string" || _name == "") return false;
	if (this.CrusaderEntityNames.find(_name) != null) return true;
	try
	{
		if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign != null && ("CrusaderTitles" in ::PaleSovereign))
		{
			foreach (_, titleList in ::PaleSovereign.CrusaderTitles)
			{
				foreach (t in titleList)
				{
					if (t != "" && _name.find(t) != null)
						return true;
				}
			}
		}
	}
	catch (e) {}
	return false;
}

::HSC_BgExt.isPaleCrusaderBrushes <- function( _brushes )
{
	if (_brushes == null || typeof _brushes != "table") return false;
	return ("_pale_crusader" in _brushes) && _brushes["_pale_crusader"] == "1";
}

::HSC_BgExt.isPaleCrusaderEntry <- function( _entry )
{
	if (_entry == null || typeof _entry != "table") return false;
	try
	{
		if (("PaleCrusader" in _entry) && _entry.PaleCrusader == true) return true;
		if (("ClassName" in _entry) && typeof _entry.ClassName == "string" && _entry.ClassName.find("pale_crusader_") != null) return true;
		if (("Brushes" in _entry) && this.isPaleCrusaderBrushes(_entry.Brushes)) return true;
		if (("BackgroundName" in _entry) && this.isPaleCrusaderName(_entry.BackgroundName)) return true;
	}
	catch (e) {}
	return false;
}

::HSC_BgExt.isPaleCrusaderCaptive <- function( _item )
{
	if (_item == null) return false;
	try
	{
		if (this.isPaleCrusaderBrushes(_item.m.HSC_Brushes)) return true;
		if (this.isPaleCrusaderName(_item.m.HSC_BackgroundName)) return true;
	}
	catch (e) {}
	return false;
}

::HSC_BgExt.isPaleCrusaderActor <- function( _actor )
{
	if (_actor == null || ::MSU.isNull(_actor)) return false;
	try
	{
		if ("ClassName" in _actor && typeof _actor.ClassName == "string" && _actor.ClassName.find("pale_crusader_") != null)
			return true;
	}
	catch (e) {}
	try
	{
		if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign != null && ("isCrusaderActor" in ::PaleSovereign) && ::PaleSovereign.isCrusaderActor(_actor))
			return true;
	}
	catch (e2) {}
	return false;
}

::HSC_BgExt.isPaleSovereignActive <- function()
{
	try
	{
		return ("PaleSovereign" in ::getroottable()) && ::PaleSovereign != null && ("isActive" in ::PaleSovereign) && ::PaleSovereign.isActive();
	}
	catch (e) {}
	return false;
}

::HSC_BgExt.HooksMod.queue([">hsc_human_slave_capture", ">mod_AC", ">mod_reforged", ">mod_local_rules"], function()
{
	// 配件兄弟的驯兽师不是单独的背景脚本：这里在新兄弟的驯犬师背景加入时改造成驯兽师（和配件兄弟在驯兽城镇招募的做法相同）
	::HSC_BgExt.HooksMod.hook("scripts/skills/backgrounds/houndmaster_background", function(q)
	{
		q.onAdded = @(__original) function()
		{
			if (::HSC_BgExt.ForceBeastmaster && this.m.IsNew && this.m.ID == "background.houndmaster")
			{
				try { this.applyBeastmasterModification(); }
				catch (e) { ::logError("mod_hsc_bg_ext: 驯兽师改造失败: " + e); }
			}
			__original();
		}
	});

	// 旧俘虏：读档时把仓库里俘虏物品的背景改成新规则的结果，提示、估价、试炼也跟着对（1.0.5）
	::HSC_BgExt.HooksMod.hook("scripts/items/misc/hsc_captive_item", function(q)
	{
		q.onDeserialize = @(__original) function( _in )
		{
			__original(_in);
			try
			{
				local fixed = ::HSC_BgExt.fixStaleBackground(this.m.HSC_Background, this.m.HSC_BackgroundName);
				if (fixed != this.m.HSC_Background)
				{
					this.m.HSC_Background = fixed;
					try { this.m.HSC_Value = ::HumanSlaveCapture.computeCaptiveValue(fixed, this.m.HSC_Level, this.m.HSC_Champion); } catch (e) {}
					this.HSC_refresh();
				}
			}
			catch (e) {}
		}

		q.HSC_buildDescription = @(__original) function()
		{
			local desc = __original();
			if (!::HSC_BgExt.isPaleCrusaderCaptive(this))
				return desc;
			if (this.HSC_isEN())
			{
				desc = ::HSC_BgExt.replaceOnce(desc, "\nLevel: ", "\nFaction: Purification Order (cannot be recruited as a living brother)\nLevel: ");
				if (!::HSC_BgExt.isPaleSovereignActive())
					desc = ::HSC_BgExt.replaceOnce(desc, "Double-click (or right-click) to recruit him into the company.", "A fanatic of the Purification Order who refuses to serve you — cannot be recruited into the company.");
			}
			else
			{
				desc = ::HSC_BgExt.replaceOnce(desc, "\n等级：", "\n阵营：净世圣廷（狂热信徒，不可招募为活人兄弟）\n等级：");
				if (!::HSC_BgExt.isPaleSovereignActive())
					desc = ::HSC_BgExt.replaceOnce(desc, "双击（或右键使用）可以将其招募为战团兄弟。", "净世圣廷的狂热信徒宁死不屈，无法招募为战团兄弟。");
			}
			return desc;
		}

		q.getTooltip = @(__original) function()
		{
			local ret = __original();
			if (::HSC_BgExt.isPaleCrusaderCaptive(this) && !::HSC_BgExt.isPaleSovereignActive())
			{
				foreach (row in ret)
				{
					if ("id" in row && row.id == 65)
						row.text = this.HSC_L(
							"使用方式：净世圣廷俘虏宁死不屈，无法招募为兄弟（可在商店出售）。",
							"How to use: Purification Order captives refuse to join your company (can still be sold in shops)."
						);
				}
			}
			return ret;
		}
	});
});

::HSC_BgExt.HooksMod.queue([">hsc_human_slave_capture", ">mod_AC", ">mod_reforged", ">mod_local_rules"], function()
{
	local H = ::HumanSlaveCapture;
	local ext = ::HSC_BgExt;
	local candidates = [];

	// 背景专属特技 mod 的老执誓者（原版执誓者和老执誓者都不动）
	// 北境扩张的 barbarian_firstborn 不是执誓者，先占住免得被“firstborn”误匹配（1.0.4）
	candidates.push(["barbarian_firstborn", "barbarian_background"]);
	candidates.push(["oathbringer", "bgp_old_oathtaker_background"]);
	candidates.push(["firstborn", "bgp_old_oathtaker_background"]);
	candidates.push(["paladin", "bgp_old_oathtaker_background"]);

	// 背景专属特技 mod 的死灵法师（1.0.6）
	candidates.push(["necromancer", "bgp_necromancer_background"]);

	// 北境扩张
	// 原版“野蛮人神选者”的类名是 barbarian_champion；barbarian_chosen 是蛮王
	candidates.push(["barbarian_champion", "barbarian_chosen_background"]);
	candidates.push(["barbarian_chosen", "barbarian_chosen_background"]);

	// 重铸的人类敌人（类名都以 rf_ 开头；传令官侍卫保持原来的兜底背景，免得被“rf_herald”误匹配）
	candidates.push(["rf_heralds_bodyguard", "sellsword_background"]);
	// 强盗男爵、元帅：背景专属特技 mod 的“统帅”，没装时退回冒险贵族；传令官：冒险贵族
	local commander = ext.hasBackground("bgp_commander_background") ? "bgp_commander_background" : "adventurous_noble_background";
	// 亡灵主宰 1.9.0 净世圣教军人类敌人映射（总部 3 位唯一传奇 Boss 在下方 onActorDeath 免疫捕获）
	candidates.push(["pale_crusader_paladin", "bgp_old_oathtaker_background"]);
	candidates.push(["pale_crusader_oathbringer", "bgp_old_oathtaker_background"]);
	candidates.push(["pale_crusader_high_priest", commander]);
	candidates.push(["pale_crusader_priest", commander]);
	candidates.push(["pale_crusader_witch_hunter", "witchhunter_background"]);
	candidates.push(["pale_crusader_battle_monk", "monk_background"]);
	candidates.push(["pale_crusader_monk", "monk_background"]);
	candidates.push(["rf_bandit_baron", commander]);
	candidates.push(["rf_herald", "adventurous_noble_background"]);
	candidates.push(["rf_marshal", commander]);
	candidates.push(["rf_fencer", "swordmaster_background"]);
	candidates.push(["rf_man_at_arms", "squire_background"]);
	candidates.push(["rf_footman_heavy", "retired_soldier_background"]);

	// 成名剑师
	candidates.push(["rr_bandit_blademaster", "rf_renowned_swordmaster_background"]);
	candidates.push(["rr_bandit_blade_dancer", "rf_renowned_swordmaster_background"]);
	candidates.push(["rr_bandit_duelist", "rf_renowned_swordmaster_background"]);
	candidates.push(["swordmaster", "rf_renowned_swordmaster_background"]);

	// 配件兄弟驯兽师
	if (::Hooks.hasMod("mod_AC"))
	{
		candidates.push(["barbarian_beastmaster", ext.BeastmasterBackground]);
		candidates.push(["beastmaster", ext.BeastmasterBackground]);
		candidates.push(["houndmaster", ext.BeastmasterBackground]);
	}

	local rules = [];
	foreach (r in candidates)
	{
		if (ext.hasBackground(r[1]))
			rules.push(r);
	}

	ext.AddedRules = clone rules;
	ext.BaseRules = clone H.BackgroundRules;
	rules.extend(H.BackgroundRules);
	H.BackgroundRules = rules;

	// 驯兽师：俘虏记录里存占位背景 hsc_ac_beastmaster_background（真实脚本，供估价、试炼等用），
	// 招募成兄弟时换回驯犬师背景并改造，存档里和配件兄弟招募的驯兽师完全一样，删掉本 mod 也不影响已招募的兄弟
	local createBrother = H.createBrother;
	H.createBrother = function( _entry, _level, _extraPerkPoints )
	{
		// Purification Order captives cannot be recruited as living brothers (also blocks FallbackToRosterIfStashFull).
		if (::HSC_BgExt.isPaleCrusaderEntry(_entry))
			return null;

		try
		{
			local fixed = ::HSC_BgExt.fixStaleBackground(_entry.Background, _entry.BackgroundName);
			if (fixed != _entry.Background)
			{
				_entry = clone _entry;
				_entry.Background = fixed;
			}
		}
		catch (e) {}

		local isBeastmaster = false;
		try { isBeastmaster = _entry.Background == ::HSC_BgExt.BeastmasterBackground; } catch (e) {}

		if (!isBeastmaster)
			return createBrother.call(this, _entry, _level, _extraPerkPoints);

		local entry = clone _entry;
		entry.Background = "houndmaster_background";
		::HSC_BgExt.ForceBeastmaster = true;
		local bro = null;
		try
		{
			bro = createBrother.call(this, entry, _level, _extraPerkPoints);
		}
		catch (e)
		{
			::HSC_BgExt.ForceBeastmaster = false;
			throw e;
		}
		::HSC_BgExt.ForceBeastmaster = false;
		return bro;
	}

	// 英文模式下的显示名
	local getNameEN = H.getBackgroundNameEN;
	H.getBackgroundNameEN = function( _background )
	{
		if (_background == "barbarian_chosen_background") return "Chosen";
		if (_background == "rf_renowned_swordmaster_background") return "Renowned Swordmaster";
		if (_background == ::HSC_BgExt.BeastmasterBackground) return "Beastmaster";
		if (_background == "bgp_old_oathtaker_background") return "Old Oathtaker";
		if (_background == "bgp_commander_background") return "Commander";
		if (_background == "bgp_necromancer_background") return "Necromancer";
		return getNameEN.call(this, _background);
	}

	// Block living recruitment of Purification Order captives via recruitCaptive (zombie conversion in Pale Sovereign bypasses this).
	if ("recruitCaptive" in H)
	{
		local baseRecruitCaptive = H.recruitCaptive;
		H.recruitCaptive = function( _item )
		{
			if (::HSC_BgExt.isPaleCrusaderCaptive(_item))
				return false;
			return baseRecruitCaptive.call(this, _item);
		};
	}

	// 净世圣廷 3 位唯一传奇 Boss（带 PaleCrusaderBoss 旗标）免疫奴隶捕获；其余净世圣廷俘虏写入 _pale_crusader 标记以禁止活人招募
	if ("onActorDeath" in H)
	{
		local baseOnActorDeath = H.onActorDeath;
		H.onActorDeath = function( _victim, _killer )
		{
			try
			{
				if (_victim != null && !::MSU.isNull(_victim) && _victim.getFlags().has("PaleCrusaderBoss"))
					return;
			}
			catch (e) {}
			local isCrusader = ::HSC_BgExt.isPaleCrusaderActor(_victim);
			local prevLen = ("Pending" in this && this.Pending != null) ? this.Pending.len() : 0;
			local ret = baseOnActorDeath.call(this, _victim, _killer);
			if (isCrusader && ("Pending" in this) && this.Pending != null && this.Pending.len() > prevLen)
			{
				for (local i = prevLen; i < this.Pending.len(); ++i)
				{
					local e = this.Pending[i];
					if (e == null || typeof e != "table")
						continue;
					e.PaleCrusader <- true;
					if (!("Brushes" in e) || e.Brushes == null || typeof e.Brushes != "table")
						e.Brushes <- {};
					e.Brushes["_pale_crusader"] <- "1";
				}
			}
			return ret;
		};
	}

	::logInfo("mod_hsc_bg_ext: 已加入 " + ext.AddedRules.len() + " 条背景规则");
});
