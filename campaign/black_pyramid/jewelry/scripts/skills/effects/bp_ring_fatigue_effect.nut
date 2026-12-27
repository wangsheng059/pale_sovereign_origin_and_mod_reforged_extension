// ============================================================
//  bp_ring_fatigue_effect.nut  →  scripts/skills/effects/
//
//  Скрытый статус-эффект, выдающий бойцу прибавку к выносливости
//  от надетого кольца BP_jewelry.
//
//  ЗАЧЕМ ОТДЕЛЬНЫЙ ЭФФЕКТ, а не _properties.Stamina в самом
//  onUpdateProperties кольца:
//   - выносливость на экране персонажа перерисовывается по
//     событиям системы НАВЫКОВ (добавление/снятие скилла), а не
//     по «использованию предмета». Поэтому при оценке кольца
//     свитком статы-через-предмет обновлялись только после
//     переоткрытия инвентаря;
//   - ровно так фатигу выдаёт fox_potion_effect из Black Pyramid
//     (onUpdate → _properties.Stamina). Эффект-навык применяется
//     надёжно и обновляет UI сразу.
//
//  Эффект БЕЗ СОСТОЯНИЯ: величину он каждый раз читает из самого
//  надетого кольца (getFatigueTotal). Поэтому ничего не нужно
//  сериализовать, и эффект самокорректируется — если кольца в
//  слоте нет, прибавка просто равна 0.
//
//  Кольцо добавляет этот эффект в onEquip/appraise и убирает в
//  onUnequip (см. bp_ring.nut).
// ============================================================

this.bp_ring_fatigue_effect <- this.inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID                  = "effects.bp_ring_fatigue";
        this.m.Name                = "戒指：疲劳";
        this.m.Icon                = "";
        this.m.IconMini            = "";
        this.m.Overlay             = "";
        this.m.Type                = this.Const.SkillType.StatusEffect;
        this.m.Order               = this.Const.SkillOrder.Perk;
        this.m.IsActive            = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsStacking          = false;
        this.m.IsHidden            = true;   // не показывать в UI
    }

    function onUpdate( _properties )
    {
        local container = this.getContainer();
        if (container == null) { return; }

        local actor = container.getActor();
        if (actor == null) { return; }

        local ring = actor.getItems().getItemAtSlot(
                         this.Const.ItemSlot.Accessory);
        if (ring == null) { return; }
        if (ring.getID() != "accessory.bp_ring") { return; }
        if (!ring.isAppraised()) { return; }

        // Выносливость — как в fox_potion_effect Чёрной Пирамиды.
        _properties.Stamina += ring.getFatigueTotal();
    }
});
