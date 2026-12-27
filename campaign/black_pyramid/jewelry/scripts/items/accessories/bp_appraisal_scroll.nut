// ============================================================
//  bp_appraisal_scroll.nut  —  Свиток Оценки
//
//  Раскрывает свойства надетой болванки ПРЯМО НА МЕСТЕ:
//  вызывает ring.appraise() у уже экипированного кольца —
//  предмет не пересоздаётся, слот не трогается.
//
//  Свиток-расходник НЕ вызывает removeSelf() (этот путь падает
//  на collectGarbage при ре-входе из equip-конвейера). Игра
//  сама удаляет usable-предмет, когда onUse вернул true —
//  ровно так устроен enchant_potion в Black Pyramid.
//
//  Цена: 100 золота.
// ============================================================

this.bp_appraisal_scroll <- this.inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();

        this.m.ID          = "misc.bp_appraisal_scroll";
        this.m.Name        = "鉴定卷轴";
        this.m.Description =
            "一份写有揭示隐藏属性咒文的手稿。将[color=#c8c8c8]属性未知的戒指" +
            "[/color]装备在佣兵的饰品栏，然后使用这张卷轴，即可永久揭示戒指的真正力量。" +
            "使用后卷轴将被消耗。";

        // m.Icon — путь ОТНОСИТЕЛЬНО gfx/ui/items/
        this.m.Icon      = "consumables/scroll.png";
        this.m.IconLarge = "";

        // SlotType.None + IsAllowedInBag=false — свиток НЕЛЬЗЯ положить
        // в сумку бойца (как зелья быка/лисы и enchant_potion). Живёт
        // только в инвентаре отряда, применяется оттуда правым кликом.
        // Это исключает конфликт с подменой слотов перка «два оружия».
        this.m.SlotType  = this.Const.ItemSlot.None;

        this.m.Value          = 100;
        this.m.IsUsable       = true;
        this.m.IsSellable     = true;
        this.m.IsAllowedInBag = false;
        this.m.ItemType       = this.Const.Items.ItemType.Usable;
    }

    function getTooltip()
    {
        return [
            { id = 1,  type = "title",
              text = "[color=#ffd87a]" + this.m.Name + "[/color]" },
            { id = 2,  type = "description", text = this.getDescription() },
            { id = 66, type = "text",        text = this.getValueString() },
            { id = 3,  type = "image",       image = this.getIcon() },
            {
                id   = 10,
                type = "hint",
                icon = "ui/icons/special.png",
                text = "揭示所选佣兵饰品栏中所戴戒指的秘密"
            }
        ];
    }

    function playInventorySound( _eventType )
    {
        this.Sound.play("sounds/items/scroll.wav",
                        this.Const.Sound.Volume.Inventory);
    }

    function onUse( _actor, _item = null )
    {
        if (_actor == null) { return false; }

        local items = _actor.getItems();
        local ring  = items.getItemAtSlot(this.Const.ItemSlot.Accessory);

        // Нет кольца BP_jewelry в слоте амулета — свиток не тратится.
        if (ring == null || ring.getID() != "accessory.bp_ring")
        {
            return false;
        }

        // Кольцо уже оценено — свиток не тратится.
        if (ring.isAppraised())
        {
            return false;
        }

        // Раскрываем кольцо НА МЕСТЕ. appraise() сам выдаёт скрытый
        // эффект выносливости — добавление навыка тут же обновляет
        // UI, без снятия/надевания и без правки equip-конвейера.
        ring.appraise();

        this.Sound.play("sounds/items/scroll.wav",
                        this.Const.Sound.Volume.Inventory);

        // return true → игра сама удаляет свиток (как enchant_potion).
        return true;
    }
});
