// Undead Curse: полоски нежити на экране персонажа и в панели хода.
// ХП нежити — зелёные, выносливость — красная, бинты мумии — на полосках брони обычным серым.
// Стиль полоски — это CSS-класс из ProgressbarStyleIdentifier; меняем класс местами и запоминаем текущий.
var UndeadCurseUI = { Hooks: {} };

UndeadCurseUI.setStyle = function (_el, _baseStyle, _newStyle)
{
	if (_el === null || _el === undefined) return;
	var current = _el.data('ucStyle') || _baseStyle;
	if (current === _newStyle) return;
	_el.find('.' + current).addBack('.' + current).removeClass(current).addClass(_newStyle);
	_el.data('ucStyle', _newStyle);
};

// Отдельный класс-перекраска для конкретной полоски (по её стилю внутри элемента).
UndeadCurseUI.setTint = function (_el, _style, _cssClass, _on)
{
	if (_el === null || _el === undefined) return;
	_el.find('.' + _style).addBack('.' + _style).toggleClass(_cssClass, _on === true);
};

// _rows: { Hitpoints, Fatigue, ArmorHead, ArmorBody }, у каждого Progressbar (и, в панели хода, ProgressbarPreview).
UndeadCurseUI.apply = function (_rows, _data)
{
	var undead = ('ucUndead' in _data) && _data.ucUndead === true;
	var S = ProgressbarStyleIdentifier;
	$.each(['Progressbar', 'ProgressbarPreview'], function (_i, _key)
	{
		// ХП нежити — зелёные (красная полоска, перекрашенная фильтром).
		if (_rows.Hitpoints && _rows.Hitpoints[_key]) _rows.Hitpoints[_key].toggleClass('uc-undead-hp', undead);   // на весь элемент полоски
		// Выносливость нежити — красная (стиль полоски ХП).
		if (_rows.Fatigue && _rows.Fatigue[_key]) { UndeadCurseUI.setStyle(_rows.Fatigue[_key], S.Fatigue, undead ? S.Hitpoints : S.Fatigue); _rows.Fatigue[_key].toggleClass('uc-undead-fatigue', undead); }
		// Бинты мумии показываются на полосках брони обычным цветом брони — значения подставляет скрипт.
	});
};

// Экран персонажа
console.log('UndeadCurse: undead_bars.js loaded');
UndeadCurseUI.Hooks.statsSet = CharacterScreenStatsModule.prototype.setProgressbarValues;
CharacterScreenStatsModule.prototype.setProgressbarValues = function (_data)
{
	UndeadCurseUI.Hooks.statsSet.call(this, _data);
	if (_data !== null && typeof (_data) === 'object') UndeadCurseUI.apply(this.mLeftStatsRows, _data);
};

// Панель хода в бою
if (typeof TacticalScreenTurnSequenceBarModule !== 'undefined') {
UndeadCurseUI.Hooks.turnStats = TacticalScreenTurnSequenceBarModule.prototype.updateStatsPanel;
TacticalScreenTurnSequenceBarModule.prototype.updateStatsPanel = function (_data)
{
	UndeadCurseUI.Hooks.turnStats.call(this, _data);
	if (_data !== null && typeof (_data) === 'object') UndeadCurseUI.apply(this.mLeftStatsRows, _data);
};
}
