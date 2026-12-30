this.black_pyramid_direwolf_champion <- this.inherit("scripts/entity/tactical/enemies/direwolf", {
    m = {
        ChampionVariant = 0  // 0 = обычный вожак (без чемпионских апгрейдов), 4/5 = настоящий чемпион
    },

    function create()
    {
        this.direwolf.create();
        this.m.Type = this.Const.EntityType.Direwolf;
        this.m.XP = this.Const.Tactical.Actor.Direwolf.XP * 1.6;
    }

    // onInit вызывается ОДИН раз при создании, ДО setupEntity. На свежем спавне
    // m.ChampionVariant ещё == 0 — поэтому здесь мы НЕ можем решать, чемпион это или нет.
    // Ставим дефолтный агент, а чемпионская логика навешивается из setupEntity
    // через applyChampionUpgrade(). При загрузке сейва m.ChampionVariant и флаг
    // isChampionDirewolf уже восстановлены — тогда вновь восстанавливаем агент и
    // (если что-то слетело) скиллы без повторного баффа статов.
    function onInit()
    {
        this.direwolf.onInit();

        // Дефолтный агент — для обычных волков и временно для чемпионов
        // (на свежем спавне setupEntity заменит его на champion_agent сразу же)
        this.m.AIAgent = this.new("scripts/ai/tactical/agents/direwolf_agent");
        this.m.AIAgent.setActor(this);

        // ПОСЛЕ ЗАГРУЗКИ САВА: m.ChampionVariant и флаг isChampionDirewolf уже
        // восстановлены через сериализацию. Стат-баффы тоже в BaseProperties (они
        // сериализуются). Перки IsSerialized=true по умолчанию — выживают.
        // А вот AIAgent НЕ сериализуется → пересоздаём.
        // direwolf_line_breaker имеет IsSerialized=false → пересоздаём (если стёрся).
        if (this.getFlags().has("isChampionDirewolf") && this.m.ChampionVariant != 0)
        {
            this._installChampionAgentAndSkills();
            this.onUpdateInjuryLayer();
        }
    }

    // Вызывается из setupEntity на свежем спавне чемпиона. Тут И статы (one-shot),
    // И флаг, И скиллы, И агент.
    function applyChampionUpgrade(_variant)
    {
        this.m.ChampionVariant = _variant;
        this.getFlags().add("isChampionDirewolf");

        // Статы — применяются ровно один раз. После save/load BaseProperties
        // уже содержит баффы (они сериализуются), повторно сюда не попадаем.
        local b = this.m.BaseProperties;
        // Elemental champion profiles already contain the final HP target.
        if (!::Elemental.enabled()) b.Hitpoints += 50;
        b.MeleeSkill   += 12;
        b.Initiative   += 35;
        b.MeleeDefense += 8;
        b.Bravery       = 200;

        this._installChampionAgentAndSkills();
        this.onUpdateInjuryLayer();
    }

    // Только агент и скиллы. Безопасен для повторного вызова (null-чеки).
    function _installChampionAgentAndSkills()
    {
        this.m.AIAgent = this.new("scripts/ai/tactical/agents/direwolf_champion_agent");
        this.m.AIAgent.setActor(this);

        local skills = this.getSkills();

        local perks = ["colossus", "nimble", "fearsome", "sundering_strikes", "devastating_strikes"];
        foreach (p in perks)
        {
            if (skills.getSkillByID("perk." + p) == null)
                skills.add(this.new("scripts/skills/perks/perk_" + p));
        }

        if (skills.getSkillByID("actives.direwolf_line_breaker") == null)
            skills.add(this.new("scripts/skills/actives/direwolf_line_breaker"));
        if (skills.getSkillByID("actives.direwolf_warcry") == null)
            skills.add(this.new("scripts/skills/actives/direwolf_warcry"));
        if (skills.getSkillByID("effects.direwolf_resolve") == null)
            skills.add(this.new("scripts/skills/effects/direwolf_resolve_effect"));
    }

    function onUpdateInjuryLayer()
    {
        if (this.m.ChampionVariant == 0)
        {
            this.direwolf.onUpdateInjuryLayer();
            return;
        }

        local v = this.m.ChampionVariant;

        this.getSprite("body").setBrush("bust_direwolf_0" + v);
        this.getSprite("head").setBrush("bust_direwolf_0" + v + "_head");

        if (this.getHitpointsPct() <= 0.66)
        {
            this.getSprite("injury").Visible = true;
        }
        else
        {
            this.getSprite("injury").Visible = false;
        }

        this.setDirty(true);
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile == null)
        {
            this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }

        // Обычный вожак — стандартная смерть
        if (this.m.ChampionVariant == 0)
        {
            this.direwolf.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }

        // ── Настоящий чемпион ─────────────────────────────────────
        if (!this.Tactical.State.isScenarioMode() && _killer != null &&
            _killer.isPlayerControlled() && _skill != null && !_skill.isRanged())
        {
            this.updateAchievement("Ulfhednar", 1, 1);
        }

        local flip = this.Math.rand(0, 100) < 50;
        this.m.IsCorpseFlipped = flip;

        local v = "0" + this.m.ChampionVariant;
        local bodySprite = this.getSprite("body");
        local headSprite = this.getSprite("head");
        local head_frenzy = this.getSprite("head_frenzy");

        // Тело
        local bodyDecal = _tile.spawnDetail("bust_direwolf_" + v + "_body_dead", this.Const.Tactical.DetailFlag.Corpse, flip);
        if (bodyDecal)
        {
            bodyDecal.Color = bodySprite.Color;
            bodyDecal.Saturation = bodySprite.Saturation;
            bodyDecal.Scale = 0.95;
        }

        // Голова
        if (_fatalityType != this.Const.FatalityType.Decapitated)
        {
            local headDecal = _tile.spawnDetail("bust_direwolf_" + v + "_head_dead", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (headDecal)
            {
                headDecal.Color = headSprite.Color;
                headDecal.Saturation = headSprite.Saturation;
                headDecal.Scale = 0.95;
            }

            if (head_frenzy.HasBrush)
            {
                local frenzyDecal = _tile.spawnDetail(head_frenzy.getBrush().Name + "_dead", this.Const.Tactical.DetailFlag.Corpse, flip);
                if (frenzyDecal) frenzyDecal.Scale = 0.95;
            }
        }
        else
        {
            local layers = ["bust_direwolf_" + v + "_head_dead"];
            if (head_frenzy.HasBrush) layers.push(head_frenzy.getBrush().Name + "_dead");
            local decap = this.Tactical.spawnHeadEffect(_tile, layers, this.createVec(0, 0), 0.0, "bust_direwolf_head_bloodpool");
            if (decap != null && decap.len() > 0)
            {
                decap[0].Color = headSprite.Color;
                decap[0].Saturation = headSprite.Saturation;
                decap[0].Scale = 0.95;
            }
            if (decap != null && decap.len() > 1 && head_frenzy.HasBrush) decap[1].Scale = 0.95;
        }

        // Стрелы / джавелины
        if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Arrow)
        {
            local d = _tile.spawnDetail("bust_direwolf_" + v + "_body_dead_arrows", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (d) d.Scale = 0.95;
        }
        else if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Javelin)
        {
            local d = _tile.spawnDetail("bust_direwolf_" + v + "_body_dead_javelin", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (d) d.Scale = 0.95;
        }

        this.spawnTerrainDropdownEffect(_tile);
        this.spawnFlies(_tile);

        // Лут + карта
        local deathLoot = this.getItems().getDroppableLoot(_killer);
        local tileLoot  = this.getLootForTile(_killer, deathLoot);

        if (this.Math.rand(1, 100) <= 75)
        {
            tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));
        }

        local wolfHasCard = ::black_pyramid_hasCard("misc.wolf_card");
        if (!wolfHasCard)
        {
            ::black_pyramid_markCardDropped("misc.wolf_card");
            local card = this.new("scripts/items/misc/wolf_card_item");
            card.m.BossName = this.getName();
            tileLoot.push(card);
        }

        // Кольцо со зверя-босса: волк — 25% синее / 60% жёлтое / 15% фиолетовое
        local wolfRing = ::bp_makeBeastRing(this, [25, 60, 15]);
        if (wolfRing != null) tileLoot.push(wolfRing);

        this.dropLoot(_tile, tileLoot, !flip);

        local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
        if (_tile == null) {
            this.Tactical.Entities.addUnplacedCorpse(corpse);
        } else {
            _tile.Properties.set("Corpse", corpse);
            this.Tactical.Entities.addCorpse(_tile);
        }

        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});
