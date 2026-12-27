// ================================================================
// black_pyramid_card_tooltip
//
// Регистрирует JS-файл ui/mods/black_pyramid/card_tooltip.js, который
// внедряет CSS для центрирования крупной картинки зверя в тултипе
// карточки (boss_card_item.nut вставляет картинку тегом [img]).
// ================================================================
::mods_registerMod("black_pyramid_card_tooltip", 1.0, "黑色金字塔 - 卡牌提示");

::mods_queue("black_pyramid_card_tooltip", null, function()
{
    ::mods_registerJS("black_pyramid/card_tooltip.js");
    this.logInfo("black_pyramid | Card tooltip JS registered");
});
