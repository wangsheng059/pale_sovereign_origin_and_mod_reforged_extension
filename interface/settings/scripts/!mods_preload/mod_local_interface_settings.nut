// Unified MSU ModSettings for standalone UI & helper tools in zz_local_interface.zip.
::LocalInterface <- {
	ID = "mod_local_interface",
	Version = "1.0.1",
	Name = "本地界面工具",
	Mod = null,
	Defaults = {
		UI_LairScout = true,
		UI_LairNamed = true,
		UI_AllRecipes = true,
		UI_SettlementPrices = true,
		UI_SituationDetails = true,
		UI_NamedItemStats = true,
		UI_BBForgeHotkey = true,
		UI_SeedTool = true
	}
};

::LocalInterface.get <- function( _id, _fallback = true )
{
	try
	{
		if (::LocalInterface.Mod != null)
		{
			local s = ::LocalInterface.Mod.ModSettings.getSetting(_id);
			if (s != null)
				return s.getValue();
		}
	}
	catch (e) {}
	if (_id in ::LocalInterface.Defaults)
		return ::LocalInterface.Defaults[_id];
	return _fallback;
};

::LocalInterface.HooksMod <- ::Hooks.register(::LocalInterface.ID, ::LocalInterface.Version, ::LocalInterface.Name);
::LocalInterface.HooksMod.require("mod_msu");

::LocalInterface.HooksMod.queue(">mod_msu", function()
{
	::LocalInterface.Mod = ::MSU.Class.Mod(::LocalInterface.ID, ::LocalInterface.Version, ::LocalInterface.Name);
	local page = ::LocalInterface.Mod.ModSettings.addPage("General", "界面与工具");

	page.addBooleanSetting("UI_LairScout", true,
		"透视营地守军",
		"开启时，大地图悬停敌方营地可直接查看守军构成（不改写存档侦察标记，关闭后立即恢复原版未知守军规则）。");

	page.addBooleanSetting("UI_LairNamed", true,
		"显示营地红装信息",
		"开启时，在敌方营地悬浮窗显示生成红装概率，以及已生成红装的图标与名称。");

	page.addBooleanSetting("UI_AllRecipes", true,
		"揭示所有炼金配方",
		"开启时，铁匠铺与炼金师界面直接显示全部可制作配方，无需先获得对应材料；关闭后恢复原版解锁条件。");

	page.addBooleanSetting("UI_SettlementPrices", true,
		"显示城镇贸易价格对比",
		"开启时，在已造访城镇的大地图悬浮窗显示当前购买价/出售价百分比及全图最高最低区间。");

	page.addBooleanSetting("UI_SituationDetails", true,
		"显示城镇事件效果详情",
		"开启时，在城镇状态（如动乱、丰收、商队抵达等）悬浮窗列出具体物价、货物数量与新兵修正数值。");

	page.addBooleanSetting("UI_NamedItemStats", true,
		"显示著名装备属性范围",
		"开启时，在红装与神器悬浮窗底部显示同款物品的随机属性上下限范围。");

	page.addBooleanSetting("UI_BBForgeHotkey", true,
		"启用汉化修改器快捷键 (Shift+E)",
		"开启后，在大地图或战斗中按 Shift+E 可打开修改器或战斗调试页，按 Ctrl+G 可打开开发控制台。关闭后这些快捷键都将停用。");

	local seedToolSetting = page.addBooleanSetting("UI_SeedTool", true,
		"启用种子筛选工具",
		"开启时，在主菜单左上角显示「种子工具」入口按钮；关闭后立即隐藏主菜单入口按钮与刷种面板（不影响已保存的种子库数据）。");
	seedToolSetting.addAfterChangeCallback(function( _oldValue )
	{
		try
		{
			if ("BBSeedTool_Notify" in ::getroottable())
				::BBSeedTool_Notify("bbseedSetEnabled", { enabled = this.getValue() == true });
		}
		catch (e) {}
	});
});

// Gate mod_namedItemStats tooltip rows without duplicating its 15 item stat tables.
::LocalInterface.HooksMod.queue([">mod_msu", ">namedItemStats"], function()
{
	foreach (script in [
		"scripts/items/weapons/named/named_weapon",
		"scripts/items/armor/named/named_armor",
		"scripts/items/helmets/named/named_helmet",
		"scripts/items/shields/named/named_shield",
		"scripts/items/weapons/named/named_crossbow",
		"scripts/items/weapons/named/named_handgonne",
		"scripts/items/armor/named/lindwurm_armor",
		"scripts/items/helmets/named/lindwurm_helmet",
		"scripts/items/weapons/artifact/artifact_weapon",
		"scripts/items/armor/artifact/artifact_armor",
		"scripts/items/helmets/artifact/artifact_helmet",
		"scripts/items/shields/artifact/artifact_shield",
		"scripts/items/weapons/artifact/artifact_crossbow",
		"scripts/items/weapons/artifact/artifact_handgonne",
		"scripts/items/shields/artifact/artifact_schract_shield"
	])
	{
		::LocalInterface.HooksMod.hook(script, function(q)
		{
			q.getTooltip = @(__original) function()
			{
				local ret = __original();
				if (::LocalInterface.get("UI_NamedItemStats", true) || ret == null)
					return ret;
				for (local i = ret.len() - 1; i >= 0; --i)
				{
					local row = ret[i];
					if (row != null && ("id" in row) && row.id == 4 && ("text" in row) && typeof row.text == "string"
						&& (row.text.find("同款著名") == 0 || row.text.find("同款神器") == 0))
					{
						ret.remove(i);
					}
				}
				return ret;
			};
		});
	}
}, ::Hooks.QueueBucket.VeryLate);

// Sanitize residual unlocalized strings ("Wildmen", "Desert") in ::Const.Strings across both launcher and launcher-free CN packages.
::LocalInterface.HooksMod.queue(">mod_msu", function()
{
	try
	{
		if (!("Strings" in ::Const))
			return;
		local S = ::Const.Strings;
		local fixed = 0;
		local mapExact = {
			["Wildmen"] = "野人",
			["Wildman"] = "野人",
			["Desert"] = "沙漠",
			["[color=#ff0000]Desert[/color]"] = "[color=#ff0000]沙漠[/color]",
			["[color=#ff0000]in the Desert[/color]"] = "[color=#ff0000]沙漠里[/color]",
			["[color=#ff0000]the Desert[/color]"] = "[color=#ff0000]沙漠[/color]"
		};
		local patchArray = function( _arr )
		{
			if (typeof _arr != "array")
				return;
			for (local i = 0; i < _arr.len(); ++i)
			{
				if (typeof _arr[i] == "string" && (_arr[i] in mapExact))
				{
					_arr[i] = mapExact[_arr[i]];
					++fixed;
				}
			}
		};
		foreach (k in ["EntityName", "EntityNamePlural", "Terrain", "TerrainAlternative", "TerrainShort"])
		{
			if (k in S)
				patchArray(S[k]);
		}
		if ("Tactical" in S && "TerrainName" in S.Tactical)
			patchArray(S.Tactical.TerrainName);
		if (fixed > 0)
			::logInfo("mod_local_interface: sanitized " + fixed + " residual English ::Const.Strings entries.");
	}
	catch (e) {}
}, ::Hooks.QueueBucket.AfterHooks);

// Fix Nested Tooltips empty popups for:
// 1) skills living outside scripts/skills/ (e.g. Accessories Companions quirks/actives under scripts/companions/);
// 2) late-registered perks missing from ::MSU.NestedTooltips.PerkIDByFilename (e.g. Black Pyramid perks);
// 3) dynamic-ID skills (e.g. pale_pet_trait, pale_tier_passive) that pass exact skillId alongside entityId.
::LocalInterface.HooksMod.queue([">mod_msu", ">mod_nested_tooltips"], function()
{
	::LocalInterface.HooksMod.hook("scripts/ui/screens/tooltip/tooltip_events", function(q)
	{
		q.general_querySkillNestedTooltipData = @(__original) function( _data )
		{
			local entityId = ("entityId" in _data) ? _data.entityId : null;
			local id = ("skillId" in _data) ? _data.skillId : null;
			local file = ("filename" in _data) ? _data.filename : null;
			if (entityId!=null && !("itemId" in _data && _data.itemId!=null))
			{
				local entity=null;
				try {entity=::Tactical.getEntityByID(entityId.tointeger());}catch(stale){}
				if (entity!=null && !::MSU.isNull(entity))
				{
					local sc=entity.getSkills();
					if (id!=null && id!="")
					{
						local live=sc.getSkillByID(id);
						if (live!=null && !::MSU.isNull(live) && !live.isGarbage()) return live.__MSU_getNestedTooltipSafe();
					}
					// Legacy links can carry only a filename even when a
					// cached, unconfigured prototype exists. Do not mistake
					// an arbitrary sibling for the requested dynamic effect.
					if ((id==null || id=="") && file!=null && file!="")
					{
						local matches=[];
						foreach (sk in sc.m.Skills)
							if (sk!=null && !::MSU.isNull(sk) && !sk.isGarbage() && sk.ClassName==file && !sk.isHidden()) matches.push(sk);
						if (matches.len()==1) return matches[0].__MSU_getNestedTooltipSafe();
						if (matches.len()>1)
						{
							local rows=[];
							foreach(sk in matches)
							{
								local desc=sk.getDescription();
								rows.push({id=rows.len()+1,type="text",icon=sk.getIcon(),text=sk.getName()+(desc==null || desc==""?"":"　"+desc)});
							}
							return rows;
						}
					}
				}
			}
			return __original(_data);
		};
	});
}, ::Hooks.QueueBucket.VeryLate);

::LocalInterface.syncNestedTooltipMaps <- function()
{
	if (!("NestedTooltips" in ::MSU))
		return;

	local skillTable = ::MSU.NestedTooltips.SkillObjectsByFilename;
	local addedSkills = 0;
	foreach (dir in [
		"scripts/companions/onequip",
		"scripts/companions/player",
		"scripts/companions/quirks",
		"scripts/companions/skills"
	])
	{
		try
		{
			foreach (path in ::IO.enumerateFiles(dir))
			{
				local arr = split(path, "/");
				local filename = arr.pop();
				while (filename in skillTable)
				{
					if (skillTable[filename] == path)
						break;
					if (arr.len() == 0)
						break;
					filename = arr.pop() + "/" + filename;
				}
				if (!(filename in skillTable))
				{
					skillTable[filename] <- path;
					++addedSkills;
				}
			}
		}
		catch (eDir) {}
	}

	local addedPerks = 0;
	try
	{
		if ("Perks" in ::Const && "LookupMap" in ::Const.Perks)
		{
			local perkMap = ::MSU.NestedTooltips.PerkIDByFilename;
			foreach (k, perk in ::Const.Perks.LookupMap)
			{
				if (perk == null || !("Script" in perk) || perk.Script == null || perk.Script == "")
					continue;
				local filename = split(perk.Script, "/").top();
				if (!(filename in perkMap))
				{
					perkMap[filename] <- perk.ID;
					++addedPerks;
				}
			}
		}
	}
	catch (ePerk) {}

	if (addedSkills > 0 || addedPerks > 0)
		::logInfo("mod_local_interface: registered " + addedSkills + " extra nested skills and " + addedPerks + " late perks.");
};

::LocalInterface.HooksMod.queue([">mod_msu", ">mod_nested_tooltips"], function()
{
	::LocalInterface.syncNestedTooltipMaps();
}, ::Hooks.QueueBucket.AfterHooks);

::LocalInterface.HooksMod.queue([">mod_msu", ">mod_nested_tooltips"], function()
{
	::LocalInterface.syncNestedTooltipMaps();
}, ::Hooks.QueueBucket.FirstWorldInit);

::LocalInterface.HooksMod.queue(">mod_msu", function()
{
    ::include("local_interface/settings_zh");
    ::Hooks.registerJS("ui/mods/local_settings_zh.js");
}, ::Hooks.QueueBucket.VeryLate);
