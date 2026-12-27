// Глобальный реестр: ID карточки -> true, если карточка уже есть у отряда.
// Заполняется дочерними карточками в create() и onDeserialize().
if (!("black_pyramid_owned_cards" in getroottable()))
{
    ::black_pyramid_owned_cards <- {};
}

this.boss_card_item <- this.inherit("scripts/items/item", {
    m = {
        EventIcon = "gfx/ui/events/event_66.png",
        BossName  = "未知的生物",
        // Полный путь к крупной картинке-карточке (264x398) для тултипа.
        // Задаётся в create() каждой дочерней карточки.
        CardImage = null
    },

    function create()
    {
        this.item.create();
        this.m.SlotType        = this.Const.ItemSlot.None;
        this.m.ItemType        = this.Const.Items.ItemType.Misc | this.Const.Items.ItemType.Loot;
        this.m.IsDroppedAsLoot = true;
        this.m.Value           = 150;
    }

    // Вызывать из дочернего create() в самом конце, после задания m.ID
    function registerCard()
    {
        ::black_pyramid_owned_cards[this.m.ID] <- true;
        this.logInfo("black_pyramid | Card registered: " + this.m.ID);
    }

    function getName() { return this.m.Name; }

    function getDescription()
    {
        if (this.m.Description == null || this.m.Description.len() == 0)
            return "这件物品让人想起一头被击败的首领。";

        local desc  = this.m.Description;
        local name  = (this.m.BossName != null && this.m.BossName.len() > 0)
                      ? this.m.BossName
                      : "未知的生物";

        local result = "";
        local token  = "%name%";
        local tlen   = token.len();
        local pos    = 0;
        while (pos < desc.len())
        {
            local found = desc.find(token, pos);
            if (found == null) { result += desc.slice(pos); break; }
            result += desc.slice(pos, found) + name;
            pos = found + tlen;
        }
        return result;
    }

    function getEventIcon()
    {
        return this.m.EventIcon;
    }

    // Полный путь (с префиксом "gfx/") к крупной картинке-карточке для тега [img].
    // Картинки лежат в gfx/ui/bp_cards/ — именно по части пути "bp_cards/" JS-стиль
    // (card_tooltip.js) находит изображение в тултипе, центрирует и масштабирует его.
    function getCardImagePath()
    {
        if (this.m.CardImage != null && this.m.CardImage.len() > 0)
            return this.m.CardImage;
        return null;
    }

    function getTooltip()
    {
        local result = [];

        result.push({ id = 1, type = "title", text = this.getName() });

        // Крупная карточка зверя: сразу под названием, по центру тултипа, над текстом.
        // Тег [img] надёжно рисует картинку в тексте тултипа; точное центрирование
        // и размер задаёт ui/mods/black_pyramid/card_tooltip.js (инъекция CSS).
        local img = this.getCardImagePath();
        if (img != null)
            result.push({ id = 2, type = "text", text = "[img]" + img + "[/img]" });

        result.push({ id = 3,  type = "description", text = this.getDescription() });
        result.push({ id = 66, type = "text",        text = this.getValueString() });

        return result;
    }

    function onSerialize(_out)
    {
        this.item.onSerialize(_out);
        _out.writeString(this.m.EventIcon);
        _out.writeString(this.m.BossName != null ? this.m.BossName : "");
    }

    function onDeserialize(_in)
    {
        this.item.onDeserialize(_in);
        this.m.EventIcon = _in.readString();
        this.m.BossName  = _in.readString();
        // При загрузке сохранения восстанавливаем флаг
        ::black_pyramid_owned_cards[this.m.ID] <- true;
        this.logInfo("black_pyramid | Card restored from save: " + this.m.ID);
    }
});
