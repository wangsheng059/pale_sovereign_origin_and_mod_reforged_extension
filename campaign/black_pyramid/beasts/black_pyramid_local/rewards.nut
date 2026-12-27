// ── Есть ли у отряда карточка босса ─────────────────────────────────
// Смотрим в обоз (а не в глобальный реестр ::black_pyramid_owned_cards):
// реестр ставится в true при ЛЮБОЙ загрузке карточки из сейва — в том
// числе проданной и лежащей в магазине города — и не сбрасывается при
// загрузке другого сохранения в той же игровой сессии. Из-за этого
// карточка могла больше никогда не выпасть.
// Карточка, выпавшая в ЭТОМ бою, ещё лежит на поле, а не в обозе: запоминаем
// время мира в момент выпадения (во время боя оно стоит на месте), чтобы
// второй такой же босс в том же бою не дал вторую карточку.
::black_pyramid_card_drop_time <- {};
::black_pyramid_markCardDropped <- function( _id )
{
    ::black_pyramid_owned_cards[_id] <- true;
    try { ::black_pyramid_card_drop_time[_id] <- ::World.getTime().Time; } catch (e) {}
};

::black_pyramid_hasCard <- function( _id )
{
    try {
        if ((_id in ::black_pyramid_card_drop_time) && ::black_pyramid_card_drop_time[_id] == ::World.getTime().Time)
            return true;
        foreach (item in ::World.Assets.getStash().getItems())
            if (item != null && item.getID() == _id) return true;
        return false;
    } catch (e) {}
    // нет мира/обоза — старое поведение
    return (_id in ::black_pyramid_owned_cards) && ::black_pyramid_owned_cards[_id];
};

local gt = ::getroottable();
// ── КОЛЬЦА СО ЗВЕРЕЙ-БОССОВ (интеграция с модом BP_jewelry) ──────────
// Каждый зверь-босс гарантированно роняет одно ОЦЕНЕННОЕ кольцо. Цвет
// (редкость) определяется индивидуальной таблицей на каждого зверя:
//   индекс 0 = Magic = СИНЕЕ, 1 = Rare = ЖЁЛТОЕ, 2 = Legendary = ФИОЛЕТОВОЕ.
// _weights = [синее%, жёлтое%, фиолетовое%], сумма = 100.
//
// Хелпер глобальный (::), потому что вызывается и из preload-хуков (паук/
// линдвурм/нахцерер/змея), и из отдельных скриптов сущностей (волк/мумия).
// Если мод колец (BP_jewelry) не установлен — this.new(bp_ring) кинет
// исключение, мы его глушим и просто не роняем кольцо (мод BP работает сам).
if (!("bp_makeBeastRing" in gt))
{
  gt.bp_makeBeastRing <- function( _self, _weights )
  {
    try
    {
      local r = _self.Math.rand(1, 100);
      local rarity = (r <= _weights[0]) ? 0
                   : (r <= _weights[0] + _weights[1]) ? 1
                   : 2;
      local ring = _self.new("scripts/items/accessories/bp_ring");
      ring.create();
      ring.setupAppraised(_self.Math.rand(0, 17), rarity);
      ring.m.IsDroppedAsLoot = true;
      return ring;
    }
    catch (e)
    {
      // Мод BP_jewelry не установлен либо изменился API — кольца не падают.
      return null;
    }
  };
}
