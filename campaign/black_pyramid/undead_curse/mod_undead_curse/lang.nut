// 默认语言设为简体中文；也可在 MSU 模组设置中切换为英语或俄语。
// ::UndeadCurse.L(en, ru) читает настройку в момент вызова. Тексты, собранные при загрузке (описания перков,
// облики форм, название ветки), пересобирает refreshLanguage — при смене языка и при входе в меню/кампанию.
local page = ::UndeadCurse.Mod.ModSettings.addPage("常规");
local langSetting = page.addEnumSetting("Language", "简体中文", ["English", "Русский", "简体中文"], "界面语言",
	"模组文本的显示语言。特技描述会立即更新；事件文本将在下次载入战役时更新。");

::UndeadCurse.isRu <- function()
{
	try { return ::UndeadCurse.Mod.ModSettings.getSetting("Language").getValue() == "Русский"; }
	catch (err) { return false; }
}

::UndeadCurse.isZh <- function()
{
	try { return ::UndeadCurse.Mod.ModSettings.getSetting("Language").getValue() == "简体中文"; }
	catch (err) { return false; }
}

::UndeadCurse.L <- function( _en, _ru, _zh = null )
{
	if (::UndeadCurse.isZh() && _zh != null) return _zh;
	return ::UndeadCurse.isRu() ? _ru : _en;
}

::UndeadCurse.refreshLanguage <- function()
{
	if ("buildFormLook" in ::UndeadCurse) ::UndeadCurse.buildFormLook();
	if ("PerkDefBuilders" in ::UndeadCurse)
		foreach (b in ::UndeadCurse.PerkDefBuilders)
			foreach (def in b())
			{
				local p = ::Const.Perks.findById(def.ID);
				if (p == null) continue;
				p.Name = def.Name;
				p.Tooltip = def.Tooltip;
			}
	try
	{
		local g = ::DynamicPerks.PerkGroups.findById("pg.uc_living_dead");
		if (g != null) g.m.Name = ::UndeadCurse.L("Living Dead", "Живой Мертвец", "活死人");
	}
	catch (err) {}
}

langSetting.addCallback(function( _newValue ) { ::UndeadCurse.refreshLanguage(); });

foreach (state in ["scripts/states/main_menu_state", "scripts/states/world_state"])
{
	::UndeadCurse.MH.hook(state, function(q) {
		q.onInit = @(__original) function()
		{
			::UndeadCurse.refreshLanguage();
			return __original();
		}
	});
}
