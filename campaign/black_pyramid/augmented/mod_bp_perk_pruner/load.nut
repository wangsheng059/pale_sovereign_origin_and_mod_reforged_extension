// 语言设置：支持英语、俄语和简体中文。
local page = ::BPPerkPruner.Mod.ModSettings.addPage("常规");
page.addEnumSetting("Language", "简体中文", ["English", "Русский", "简体中文"], "界面语言",
	"按钮与提示文本的显示语言。");

// L(en, ru, zh)：根据模组设置即时选择界面语言。
::BPPerkPruner.isRu <- function()
{
	return ::BPPerkPruner.Mod.ModSettings.getSetting("Language").getValue() == "Русский";
}
::BPPerkPruner.isZh <- function()
{
	return ::BPPerkPruner.Mod.ModSettings.getSetting("Language").getValue() == "简体中文";
}
::BPPerkPruner.L <- function( _en, _ru, _zh = null )
{
	if (::BPPerkPruner.isZh() && _zh != null) return _zh;
	return ::BPPerkPruner.isRu() ? _ru : _en;
}

// Ветки Reforged по видам оружия (коллекция pgc.rf_weapon) + стиль «Стрелок».
::BPPerkPruner.Groups <- {
	melee = ["pg.rf_axe", "pg.rf_cleaver", "pg.rf_dagger", "pg.rf_flail", "pg.rf_hammer", "pg.rf_mace", "pg.rf_polearm", "pg.rf_spear", "pg.rf_sword"],
	ranged = ["pg.rf_bow", "pg.rf_crossbow", "pg.rf_throwing", "pg.rf_ranged"]
};

// Состояние кнопки: 0 — удалять нечего (или идёт бой), 1 — можно, 2 — заблокировано изученным перком.
::BPPerkPruner.getState <- function( _bro, _kind )
{
	if (::Tactical.isActive()) return 0;
	local tree = _bro.getPerkTree();
	local present = ::BPPerkPruner.Groups[_kind].filter(@(_, _id) tree.hasPerkGroup(_id));
	if (present.len() == 0) return 0;

	foreach (id in present)
	{
		foreach (row in ::DynamicPerks.PerkGroups.findById(id).getTree())
		{
			foreach (perkID in row)
				if (_bro.getSkills().hasSkill(perkID)) return 2;
		}
	}
	return 1;
}

::BPPerkPruner.removeGroups <- function( _bro, _kind )
{
	if (::BPPerkPruner.getState(_bro, _kind) != 1) return false;
	local tree = _bro.getPerkTree();
	foreach (id in ::BPPerkPruner.Groups[_kind])
		if (tree.hasPerkGroup(id)) tree.removePerkGroup(id);
	return true;
}

// Состояние кнопок едет в интерфейс вместе с данными брата.
::BPPerkPruner.MH.hook("scripts/ui/global/data_helper", function(q) {
	q.convertEntityToUIData = @(__original) function( _entity, _activeEntity )
	{
		local result = __original(_entity, _activeEntity);
		if (_entity != null && result != null && ::MSU.isKindOf(_entity, "player"))
			result.bpPruner <- {
				melee = ::BPPerkPruner.getState(_entity, "melee"),
				ranged = ::BPPerkPruner.getState(_entity, "ranged"),
				meleeLabel = ::BPPerkPruner.L("-M", "-Б", "近战"),
				rangedLabel = ::BPPerkPruner.L("-R", "-Д", "远程")
			};
		return result;
	}
});

// Обработчик кнопки: [ID брата, "melee" | "ranged"] -> обновлённые данные брата (как при изучении перка).
::BPPerkPruner.MH.hook("scripts/ui/screens/character/character_screen", function(q) {
	q.bpPruner_onRemoveGroups <- function( _data )
	{
		local bro = ::Tactical.getEntityByID(_data[0]);
		if (bro == null || !::MSU.isKindOf(bro, "player")) return null;
		if (!(_data[1] in ::BPPerkPruner.Groups)) return null;
		if (!::BPPerkPruner.removeGroups(bro, _data[1])) return null;
		return ::UIDataHelper.convertEntityToUIData(bro, null);
	}
});

local tooltip = function( _titleEn, _titleRu, _titleZh, _groupsEn, _groupsRu, _groupsZh )
{
	return ::MSU.Class.CustomTooltip(function( _data ) {
		local L = ::BPPerkPruner.L;
		return [
			{ id = 1, type = "title", text = L(_titleEn, _titleRu, _titleZh) },
			{ id = 2, type = "description", text = L("Permanently removes these perk groups from the brother's perk tree: " + _groupsEn + ". They cannot be restored.",
				"Навсегда убирает из дерева перков брата ветки: " + _groupsRu + ". Вернуть их будет нельзя.",
				"永久移除该角色技能树中的以下分支：" + _groupsZh + "。此操作无法撤销。") },
			{ id = 3, type = "hint", text = L("Click twice to confirm.", "Нажмите дважды, чтобы подтвердить.", "连续点击两次以确认操作。") },
			{ id = 4, type = "hint", text = L("Unavailable if the brother has learned a perk from these groups, has none of them, or during combat.",
				"Недоступно, если у брата изучен перк из этих веток, если таких веток у него нет или идёт бой.",
				"若角色已学习这些分支中的特技、没有对应分支，或当前正在战斗，则无法使用。") }
		];
	});
}

::BPPerkPruner.Mod.Tooltips.setTooltips({
	Melee = tooltip("Remove melee weapon perk groups", "Удалить ветки оружия ближнего боя", "移除近战武器特技分支",
		"axe, cleaver, dagger, flail, hammer, mace, polearm, spear, sword",
		"топоры, секачи, кинжалы, цепы, молоты, булавы, древковое, копья, мечи",
		"斧、砍刀、匕首、连枷、锤、钉头锤、长柄武器、长矛和剑"),
	Ranged = tooltip("Remove ranged weapon perk groups", "Удалить ветки оружия дальнего боя", "移除远程武器特技分支",
		"bow, crossbow, throwing and the Ranged fighting style",
		"луки, арбалеты, метательное и стиль «Стрелок»",
		"弓、弩、投掷武器和“远程射手”战斗风格")
});
