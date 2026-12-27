local BP = ::LocalBlackPyramid;
::mods_hookExactClass("entity/tactical/enemies/spider", function(o) {
    local originalOnDeath = o.onDeath;
    local originalOnInit  = o.onInit;

    o.onInit = function()
    {
        originalOnInit();
        if (this.getFlags().has("isChampionSpider")) BP.setupSpider(this, true);
    }

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        // Элитный красный миньон
        if (this.getFlags().has("isEliteSpiderMinion"))
        {
            if (_tile != null)
            {
                local flip = this.Math.rand(0, 100) < 50;
                this.m.IsCorpseFlipped = flip;
                local scale = this.m.Size;
                local offsetY = -10.0 * (1.0 - scale);
                local offset = this.createVec(0, offsetY);

                local bodyDecal = _tile.spawnDetail("bust_spider_body_06_dead", this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                if (bodyDecal != null) bodyDecal.Scale = scale;

                if (_fatalityType != this.Const.FatalityType.Decapitated) {
                    local headDecal = _tile.spawnDetail("bust_spider_head_06_dead", this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                    if (headDecal != null) headDecal.Scale = scale;
                } else {
                    local layers = ["bust_spider_head_06_dead"];
                    local decap = this.Tactical.spawnHeadEffect(_tile, layers, offset, 0.0, "bust_spider_01_bloodpool");
                    if (decap != null && decap.len() > 0) decap[0].Scale = scale * 0.95;
                }

                this.spawnTerrainDropdownEffect(_tile);
                this.spawnFlies(_tile);
                local tileLoot = this.getLootForTile(_killer, []);
                this.dropLoot(_tile, tileLoot, !flip);
                local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
                _tile.Properties.set("Corpse", corpse);
                this.Tactical.Entities.addCorpse(_tile);
            }
            this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }

        // Обычный паук
        if (!this.getFlags().has("isChampionSpider") || BP.isOwned(this)) {
            return originalOnDeath(_killer, _skill, _tile, _fatalityType);
        }

        // Босс — миньоны разбегаются
        this.logInfo("black_pyramid | Spider champion onDeath ACTIVE");

        // Все следующие операции (миньоны, спрайты трупа, лут) обёрнуты в
        // try/catch с подробным логированием. Если в одной из секций что-то
        // упадёт (например, отсутствующий brush для трупа или нул-сущность
        // в списке миньонов) — это НЕ должно блокировать дроп карты и
        // золота. Раньше любая ошибка в первой половине onDeath ломала
        // выполнение и лут не падал.
        try {
            local entities = this.Tactical.Entities.getInstancesOfFaction(this.getFaction());
            foreach (e in entities)
            {
                if (e == null) continue;
                if (e.getID() == this.getID()) continue;
                if (e.getFlags().has("isSpiderlingMinion"))
                {
                    e.getBaseProperties().Bravery = 0;
                    e.setMoraleState(this.Const.MoraleState.Fleeing);
                }
            }
        } catch (e1) {
            this.logError("black_pyramid | Spider boss onDeath: minion flee error: " + e1);
        }

        if (_tile == null) {
            // Тайла нет (босс умер вне сцены/при ретрите) — лут дропать некуда,
            // выходим штатно.
            this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }

        local flip = this.Math.rand(0, 100) < 50;
        this.m.IsCorpseFlipped = flip;

        // ─── Спрайты трупа (визуал; ошибки в этой секции НЕ должны блокировать лут) ───
        try {
            local bodySprite = this.getSprite("body");
            local headSprite = this.getSprite("head");
            local bodyBrushDead = bodySprite.getBrush().Name + "_dead";
            local headBrushDead = headSprite.getBrush().Name + "_dead";
            local scale = bodySprite.Scale;
            local offset = this.createVec(0, -10.0 * (1.0 - scale));

            local bd = _tile.spawnDetail(bodyBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip, offset);
            if (bd != null) { bd.Color = bodySprite.Color; bd.Saturation = bodySprite.Saturation; bd.Scale = scale; }

            if (_fatalityType != this.Const.FatalityType.Decapitated) {
                local hd = _tile.spawnDetail(headBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                if (hd != null) { hd.Color = headSprite.Color; hd.Saturation = headSprite.Saturation; hd.Scale = scale; }
            } else {
                local fx = this.Tactical.spawnHeadEffect(_tile, [headBrushDead], offset, 0.0, "bust_spider_01_bloodpool");
                if (fx != null && fx.len() > 0) { fx[0].Color = headSprite.Color; fx[0].Saturation = headSprite.Saturation; fx[0].Scale = scale * 0.95; }
            }

            if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Arrow) {
                local ad = _tile.spawnDetail(bodyBrushDead + "_arrows", this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                if (ad != null) ad.Scale = scale;
            }
            if (_fatalityType == this.Const.FatalityType.Disemboweled) {
                local gd = _tile.spawnDetail("bust_spider_gut", this.Const.Tactical.DetailFlag.Corpse, flip);
                if (gd != null) gd.Scale = scale;
            } else if (_fatalityType == this.Const.FatalityType.Smashed) {
                local sd = _tile.spawnDetail("bust_spider_skull", this.Const.Tactical.DetailFlag.Corpse, flip);
                if (sd != null) sd.Scale = scale;
            }

            this.spawnTerrainDropdownEffect(_tile);
            this.spawnFlies(_tile);
        } catch (e2) {
            this.logError("black_pyramid | Spider boss onDeath: corpse sprite error (loot will still drop): " + e2);
        }

        // ─── ЛУТ. КРИТИЧЕСКАЯ СЕКЦИЯ — должна выполниться при любых ошибках выше ───
        try {
            local deathLoot = this.getItems().getDroppableLoot(_killer);
            local tileLoot = this.getLootForTile(_killer, deathLoot);

            // Босс-паук с шансом 75% роняет золотой слиток.
            if (this.Math.rand(1, 100) <= 75)
            {
                tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));
                this.logInfo("black_pyramid | Spider boss: gold ingot added to loot");
            }

            // Карточка босса — 100% шанс пока у отряда её нет.
            local spiderHasCard = ::black_pyramid_hasCard("misc.spider_card");
            this.logInfo("black_pyramid | Spider card check. Boss: " + this.getName() + ". Already have: " + spiderHasCard.tostring());
            if (!spiderHasCard)
            {
                this.logInfo("black_pyramid | Spider card DROP!");
                ::black_pyramid_markCardDropped("misc.spider_card");
                local card = this.new("scripts/items/misc/spider_card_item");
                card.m.BossName = this.getName();
                tileLoot.push(card);
            }

            // Кольцо со зверя-босса: паук — 25% синее / 60% жёлтое / 15% фиолетовое
            local spiderRing = ::bp_makeBeastRing(this, [25, 60, 15]);
            if (spiderRing != null) tileLoot.push(spiderRing);

            this.dropLoot(_tile, tileLoot, !flip);
            this.logInfo("black_pyramid | Spider boss loot dropped: " + tileLoot.len() + " items");
        } catch (e3) {
            this.logError("black_pyramid | Spider boss onDeath: LOOT DROP FAILED: " + e3);
        }

        // ─── Труп для авто-loot после боя ───
        try {
            local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
            _tile.Properties.set("Corpse", corpse);
            this.Tactical.Entities.addCorpse(_tile);
        } catch (e4) {
            this.logError("black_pyramid | Spider boss onDeath: corpse generation error: " + e4);
        }

        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});

// ── Lindwurm tail: кастомная смерть для хвоста чемпиона ─────────
::mods_hookExactClass("entity/tactical/enemies/lindwurm_tail", function(o) {
    local originalOnDeath = o.onDeath;

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        if (!this.getFlags().has("isChampionLindwurm") || BP.isOwned(this)) {
            return originalOnDeath(_killer, _skill, _tile, _fatalityType);
        }

        local flip = this.Math.rand(0, 100) < 50;
        if (_tile != null) {
            this.m.IsCorpseFlipped = flip;
            local body = this.getSprite("body");
            // brush уже bust_lindwurm_tail_02 → + _dead
            local tailBrushDead = body.getBrush().Name + "_dead";
            local decal = _tile.spawnDetail(tailBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip);
            if (decal != null) { decal.Color = body.Color; decal.Saturation = body.Saturation; decal.Scale = 0.95; }
            this.spawnTerrainDropdownEffect(_tile);
        }
        local tileLoot = this.getLootForTile(_killer, []);
        this.dropLoot(_tile, tileLoot, !flip);
        local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
        if (_tile == null) this.Tactical.Entities.addUnplacedCorpse(corpse);
        else { _tile.Properties.set("Corpse", corpse); this.Tactical.Entities.addCorpse(_tile); }
        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});

// ── DEBUG: HP хвоста линдвурма (ищем основной баг) ─────────────────────────────
// Гипотеза про Hardened ПРОВЕРЕНА: Hardened ЗАДУМАЛ хвосту 500 HP
// (::Const.Tactical.Actor.HD_LindwurmTail.Hitpoints = 500) — 1 HP это НЕ задумка.
// Подозрение: в hd lindwurm_tail.onInit сперва actor.onInit() (ставит ТЕКУЩИЕ hp из
// базовых свойств), и лишь ПОТОМ HD_onInitStatsAndSkills() пишет базе Hitpoints=500;
// create у хвоста ВЫПИЛЕН (wipeClass), поэтому на момент actor.onInit() база = дефолт.
// Принудительную починку hp НЕ ставим — нужно увидеть в логе сырое текущее/макс hp,
// базу и позицию хвоста, чтобы подтвердить корень. Фикс добавим после прогона логов.
if (!("BP_DebugLindwurm" in this.getroottable())) ::BP_DebugLindwurm <- false;

// ВНИМАНИЕ: не хукаем onSpawned у lindwurm_tail — такого метода у класса НЕТ
// (modern_hooks падает на "the index 'onSpawned' does not exist"). Всю инфу по хвосту
// (HP/база/позиция) логируем из хука головы — к концу её onInit хвост уже заспавнен
// (setupTail) и заполнен (общий post-onInit fill Hardened), так что HP уже итоговый.
::mods_hookExactClass("entity/tactical/enemies/lindwurm", function(o) {
    if (!("onInit" in o)) return;
    local origOnInit = o.onInit;
    o.onInit = function()
    {
        origOnInit();
        if (!::BP_DebugLindwurm) return;
        local tile = this.isPlacedOnMap() ? this.getTile() : null;
        local tail = ("Tail" in this.m && this.m.Tail != null && !this.m.Tail.isNull()) ? this.m.Tail : null;
        local tailInfo = "null (ещё не заспавнен?)";
        if (tail != null)
        {
            local ttile = tail.isPlacedOnMap() ? tail.getTile() : null;
            tailInfo = tail.getName() + " HP=" + tail.getHitpoints() + "/" + tail.getHitpointsMax()
                + " baseHP=" + tail.getBaseProperties().Hitpoints
                + " pos=" + (ttile != null ? (ttile.Coords.X + "," + ttile.Coords.Y) : "off-map");
        }
        this.logInfo("black_pyramid | DBG lindwurm onInit: " + this.getName()
            + " HP=" + this.getHitpoints() + "/" + this.getHitpointsMax()
            + " champion=" + this.getFlags().has("isChampionLindwurm")
            + " pos=" + (tile != null ? (tile.Coords.X + "," + tile.Coords.Y) : "off-map")
            + " | Tail: " + tailInfo);
    };
});

::mods_hookExactClass("entity/tactical/enemies/ghoul", function(o) {
    local originalOnInit       = o.onInit;
    local originalOnDeath      = o.onDeath;
    local originalOnAfterDeath = o.onAfterDeath;

    o.onInit = function()
    {
        originalOnInit();
        if (this.getFlags().has("isChampionGhoul")) BP.setupGhoul(this, true);
    }

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        originalOnDeath(_killer, _skill, _tile, _fatalityType);
        if (!this.getFlags().has("isChampionGhoul") || BP.isOwned(this)) return;
        if (_tile == null) return;

        local tileLoot = [];
        if (this.Math.rand(1, 100) <= 75)
            tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));

        // Нахцерер — один и тот же зверь, но с двумя скинами (m.BossVariant: 5 или 6,
        // выбирается детерминированно от ID босса в setupEntity/onInit).
        //   скин 5 (bust_ghoul_05) -> обычная карточка нахцерера
        //   скин 6 (bust_ghoul_06) -> карточка Старого Нахцерера
        // Это карта-ключ: всего одна на прохождение. Если у отряда уже есть
        // ЛЮБАЯ из двух карточек — больше никакая не выпадает.
        local hasAnyNachCard =
            ::black_pyramid_hasCard("misc.nachzehrer_card") ||
            ::black_pyramid_hasCard("misc.nachzehrer_old_card");

        local variant = this.getFlags().has("LocalBP_GhoulVariant") ? this.getFlags().get("LocalBP_GhoulVariant")
                                                  : (5 + (this.Math.abs(this.getID()) % 2));

        local cardId     = null;
        local cardScript = null;
        if (!hasAnyNachCard)
        {
            if (variant == 6)
            {
                cardId     = "misc.nachzehrer_old_card";
                cardScript = "scripts/items/misc/nachzehrer_old_card_item";
            }
            else
            {
                cardId     = "misc.nachzehrer_card";
                cardScript = "scripts/items/misc/nachzehrer_card_item";
            }
        }

        this.logInfo("black_pyramid | Nachzehrer card check. Boss: " + this.getName() + ". variant=" + variant + " hasAnyNachCard=" + hasAnyNachCard.tostring() + " -> " + (cardId == null ? "none" : cardId));
        if (cardScript != null)
        {
            this.logInfo("black_pyramid | Nachzehrer card DROP: " + cardId);
            ::black_pyramid_markCardDropped(cardId);
            local card = this.new(cardScript);
            card.m.BossName = this.getName();
            tileLoot.push(card);
        }
        // Кольцо со зверя-босса: нахцерер — 25% синее / 60% жёлтое / 15% фиолетовое
        local nachRing = ::bp_makeBeastRing(this, [25, 60, 15]);
        if (nachRing != null) tileLoot.push(nachRing);
        if (tileLoot.len() > 0) this.dropLoot(_tile, tileLoot, false);
    }

    o.onAfterDeath = function(_tile)
    {
        if (!this.getFlags().has("isChampionGhoul") || BP.isOwned(this)) { originalOnAfterDeath(_tile); return; }
        if (_tile == null) return;
        // Освобождаем братьев из кастомного swallow
        local bossSwallow = this.getSkills().getSkillByID("actives.ghoul_boss_swallow");
        if (bossSwallow != null) bossSwallow.releaseAll(_tile);
        // Освобождаем из ванильного swallow_whole на случай если он тоже сработал
        local vanillaSwallow = this.getSkills().getSkillByID("actives.swallow_whole");
        if (vanillaSwallow != null && vanillaSwallow.getSwallowedEntity() != null)
        {
            local e = vanillaSwallow.getSwallowedEntity();
            this.Tactical.addEntityToMap(e, _tile.Coords.X, _tile.Coords.Y);
            e.getFlags().set("Devoured", false);
            local slime = e.getSprite("dirt");
            slime.setBrush("bust_slime"); slime.Visible = true;
        }
    }
});
::mods_hookExactClass("entity/tactical/enemies/lindwurm", function(o) {
    local originalOnDeath = o.onDeath;

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        if (!this.getFlags().has("isChampionLindwurm") || BP.isOwned(this)) {
            return originalOnDeath(_killer, _skill, _tile, _fatalityType);
        }

        this.logInfo("black_pyramid | Lindwurm champion onDeath ACTIVE");

        if (_tile == null) { this.actor.onDeath(_killer, _skill, _tile, _fatalityType); return; }

        local flip = this.Math.rand(0, 100) < 50;
        this.m.IsCorpseFlipped = flip;
        local bodySprite = this.getSprite("body");
        local headSprite = this.getSprite("head");
        local bodyBrushDead = bodySprite.getBrush().Name + "_dead";
        local headBrushDead = headSprite.getBrush().Name + "_dead";

        local bd = _tile.spawnDetail(bodyBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip);
        if (bd != null) { bd.Color = bodySprite.Color; bd.Saturation = bodySprite.Saturation; bd.Scale = 1.05; }

        if (_fatalityType != this.Const.FatalityType.Decapitated) {
            local hd = _tile.spawnDetail(headBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip);
            if (hd != null) { hd.Color = headSprite.Color; hd.Saturation = headSprite.Saturation; hd.Scale = 0.95; }
        } else {
            local fx = this.Tactical.spawnHeadEffect(_tile, [headBrushDead], this.createVec(0, 0), 0.0, "bust_lindwurm_head_01_bloodpool");
            if (fx != null && fx.len() > 0) { fx[0].Color = headSprite.Color; fx[0].Saturation = headSprite.Saturation; fx[0].Scale = 0.95; }
        }

        if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Arrow) {
            local d = _tile.spawnDetail(bodyBrushDead + "_arrows", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (d) d.Scale = 1.05;
        } else if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Javelin) {
            local d = _tile.spawnDetail(bodyBrushDead + "_javelin", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (d) d.Scale = 1.05;
        }

        this.spawnTerrainDropdownEffect(_tile);
        this.spawnFlies(_tile);
        local tileLoot = this.getLootForTile(_killer, []);

        // Линдвурм: шанс слитка 85%
        if (this.Math.rand(1, 100) <= 85)
        {
            tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));
        }
        local lindwurmRoll = this.Math.rand(1, 100);
        local lindwurmHasCard = ::black_pyramid_hasCard("misc.lindwurm_card");
        this.logInfo("black_pyramid | Lindwurm card roll: " + lindwurmRoll + "/100. Boss: " + this.getName() + ". Already have: " + lindwurmHasCard.tostring());
        if (lindwurmRoll <= 100 && !lindwurmHasCard)
        {
            this.logInfo("black_pyramid | Lindwurm card DROP!");
            ::black_pyramid_markCardDropped("misc.lindwurm_card");
            local card = this.new("scripts/items/misc/lindwurm_card_item");
            card.m.BossName = this.getName();
            tileLoot.push(card);
        }

        // Кольцо со зверя-босса: линдвурм — 20% синее / 55% жёлтое / 25% фиолетовое
        local lindwurmRing = ::bp_makeBeastRing(this, [20, 55, 25]);
        if (lindwurmRing != null) tileLoot.push(lindwurmRing);

        this.dropLoot(_tile, tileLoot, !flip);
        local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
        _tile.Properties.set("Corpse", corpse);
        this.Tactical.Entities.addCorpse(_tile);
        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});


// ────────────────────────────────────────────────
// Serpent boss: восстановление boss-навыков/AI после загрузки сейва
// + дроп слитка золота и карточки змеи (только для босса)
// Гейт: флаг isChampionSerpent. Обычные змеи идут по ванильным веткам.
// ────────────────────────────────────────────────
::mods_hookExactClass("entity/tactical/enemies/serpent", function(o) {
    local originalOnInit         = o.onInit;
    local originalGetLootForTile = o.getLootForTile;

    o.onInit = function()
    {
        originalOnInit();
        if (this.getFlags().has("isChampionSerpent")) BP.setupSerpent(this);
    }

    o.getLootForTile = function( _killer, _loot )
    {
        if (!this.getFlags().has("isChampionSerpent") || BP.isOwned(this))
            return originalGetLootForTile(_killer, _loot);

        // Boss-only: слиток золота + карточка змеи (если ещё не получена)
        if (_killer == null
            || _killer.getFaction() == this.Const.Faction.Player
            || _killer.getFaction() == this.Const.Faction.PlayerAnimals)
        {
            if (this.Math.rand(1, 100) <= 75)
                _loot.push(this.new("scripts/items/loot/gold_ingot_item"));

            local serpentHasCard = ::black_pyramid_hasCard("misc.serpent_card");
            this.logInfo("black_pyramid | Serpent card check. Boss: " + this.getName() + ". Already have: " + serpentHasCard.tostring());
            if (!serpentHasCard)
            {
                this.logInfo("black_pyramid | Serpent card DROP!");
                ::black_pyramid_markCardDropped("misc.serpent_card");
                local card = this.new("scripts/items/misc/serpent_card_item");
                card.m.BossName = this.getName();
                _loot.push(card);
            }

            // Кольцо со зверя-босса: змея — 20% синее / 55% жёлтое / 25% фиолетовое
            local serpentRing = ::bp_makeBeastRing(this, [20, 55, 25]);
            if (serpentRing != null) _loot.push(serpentRing);
        }

        return originalGetLootForTile(_killer, _loot);
    }
});
