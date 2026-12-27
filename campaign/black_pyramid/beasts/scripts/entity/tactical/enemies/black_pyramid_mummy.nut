// Мумия-босс. Спаунится через troop.Vampire.Script для всех вампиров,
// но превращение в мумию применяется ТОЛЬКО если setupEntity
// подтвердил босса флагом isChampionMummy_confirmed.
// Без флага — обычный ванильный вампир (с Reforged хуками).

this.black_pyramid_mummy <- this.inherit("scripts/entity/tactical/enemies/vampire", {
    m = {
        MummyHead = "08"
    },

    function create()
    {
        // НЕ переопределяем спрайты/AI здесь — флага ещё нет (ставится setupEntity ПОСЛЕ create).
        // Reforged's vampire.create() устанавливает m.BodySprites/HeadSprites для вампиров,
        // если их перебить здесь, ВСЕ вампиры (включая обычных) станут скелетами.
        this.vampire.create();
    }

    function onInit()
    {
        this.vampire.onInit();

        // Без флага — обычный вампир, ничего не меняем.
        if (!this.getFlags().has("isChampionMummy_confirmed"))
        {
            return;
        }

        // ── Превращаем в мумию ──────────────────────────────────────────

        local headVariant = this.Math.rand(8, 13);
        this.m.MummyHead = format("%02d", headVariant);

        // Спрайт-массивы для Reforged'ового onUpdateInjuryLayer.
        // Все 3 уровня одинаковые → мумия всегда выглядит как скелет.
        this.m.BodySprites = [
            "bust_skeleton_body_08",
            "bust_skeleton_body_08",
            "bust_skeleton_body_08"
        ];
        this.m.HeadSprites = [
            "bust_skeleton_head_" + this.m.MummyHead,
            "bust_skeleton_head_" + this.m.MummyHead,
            "bust_skeleton_head_" + this.m.MummyHead
        ];
        if ("VampireBloodHeadSprites" in this.m)
        {
            this.m.VampireBloodHeadSprites = [
                ["bust_base_undead"],
                ["bust_base_undead"],
                ["bust_base_undead"]
            ];
        }

        // Принудительно ставим спрайты (vampire.onInit уже создал все слои)
        this.getSprite("body").setBrush("bust_skeleton_body_08");
        if (this.hasSprite("head"))
            this.getSprite("head").setBrush("bust_skeleton_head_" + this.m.MummyHead);

        // Скрываем вампирские слои (включая Reforged-специфичные)
        local toHide = [
            "hair", "beard", "beard_top", "head_detail", "body_detail",
            "dirt", "body_blood", "rf_vampire_blood_head", "old_rf_vampire_blood_head"
        ];
        foreach (name in toHide)
        {
            if (this.hasSprite(name))
            {
                this.getSprite(name).Visible = false;
                this.getSprite(name).Alpha = 0;
            }
        }

        foreach (name in ["old_body", "old_head"])
        {
            if (this.hasSprite(name))
            {
                this.getSprite(name).Visible = false;
                this.getSprite(name).Alpha = 0;
                this.getSprite(name).setBrush("bust_base_undead");
            }
        }

        // Убираем darkflight — мумия не летает.
        // removeByID не существует в ванильном BB — используем getSkillByID + remove.
           local darkflight = this.getSkills().getSkillByID("actives.darkflight");
           if (darkflight != null)
           darkflight.removeSelf();

        // Иммунитеты
        this.m.BaseProperties.IsImmuneToPoison = true;
        this.m.BaseProperties.IsImmuneToBleeding = true;

        // AI скелета — не знает про darkflight, не будет пытаться летать
        this.m.AIAgent = this.new("scripts/ai/tactical/agents/skeleton_melee_agent");
        this.m.AIAgent.setActor(this);

        // Miasma aura
        if (this.getSkills().getSkillByID("effects.mummy_miasma_aura") == null)
            this.getSkills().add(this.new("scripts/skills/effects/mummy_miasma_aura_skill"));

        this.logInfo("black_pyramid | Mummy boss confirmed in onInit: skin + immunities + AI set, darkflight removed");
    }

    function onUpdateInjuryLayer()
    {
        if (!this.getFlags().has("isChampionMummy_confirmed"))
        {
            // Для обычных вампиров — вызываем Reforged'овый onUpdateInjuryLayer
            this.vampire.onUpdateInjuryLayer();
            return;
        }

        local headName = this.m.MummyHead;

        this.getSprite("body").setBrush("bust_skeleton_body_08");
        this.getSprite("body_injury").setBrush("bust_skeleton_body_08_injured");
        this.getSprite("head").setBrush("bust_skeleton_head_" + headName);
        this.getSprite("injury").setBrush("bust_skeleton_head_05_injured");
        this.getSprite("body_injury").Visible = this.m.WasInjured;
        this.getSprite("injury").Visible = this.m.WasInjured;

        local toHide = [
            "hair", "beard", "beard_top", "head_detail", "body_detail",
            "dirt", "body_blood", "rf_vampire_blood_head", "old_rf_vampire_blood_head"
        ];
        foreach (name in toHide)
        {
            if (this.hasSprite(name))
            {
                this.getSprite(name).Visible = false;
                this.getSprite(name).Alpha = 0;
            }
        }

        foreach (name in ["old_body", "old_head"])
        {
            if (this.hasSprite(name))
            {
                this.getSprite(name).Visible = false;
                this.getSprite(name).Alpha = 0;
                this.getSprite(name).setBrush("bust_base_undead");
            }
        }

        this.setDirty(true);
    }

    function onDamageReceived( _attacker, _skill, _hitInfo )
    {
        if (this.getFlags().has("isChampionMummy_confirmed"))
        {
            if (this.getHitpointsPct() <= 0.333)
            {
                this.m.WasInjured = true;
            }
        }

        this.actor.onDamageReceived(_attacker, _skill, _hitInfo);
    }

    function assignRandomEquipment()
    {
        if (this.getFlags().has("isChampionMummy_confirmed"))
        {
            this.m.Items.equip(this.new("scripts/items/weapons/named/named_khopesh"));
        }
        else
        {
            this.vampire.assignRandomEquipment();
        }
    }

    function onDeath(_killer, _skill, _tile, _fatalityType)
    {
        this.vampire.onDeath(_killer, _skill, _tile, _fatalityType);

        if (!this.getFlags().has("isChampionMummy_confirmed")) return;
        if (_tile == null) return;

        // Кольцо со зверя-босса: мумия — 15% синее / 65% жёлтое / 20% фиолетовое.
        // Падает гарантированно (отдельно от золота и карточки, у которых свои шансы).
        local mummyRing = ::bp_makeBeastRing(this, [15, 65, 20]);
        if (mummyRing != null) this.dropLoot(_tile, [mummyRing], false);

        if (this.Math.rand(1, 100) <= 75)
        {
            local goldLoot = [this.new("scripts/items/loot/gold_ingot_item")];
            this.dropLoot(_tile, goldLoot, false);
        }

        local roll = this.Math.rand(1, 100);
        local mummyHasCard = ::black_pyramid_hasCard("misc.mummy_card");
        this.logInfo("black_pyramid | Mummy card roll: " + roll + "/100. Boss: " + this.getName() + ". Already have: " + mummyHasCard.tostring());
        if (!mummyHasCard)
        {
            this.logInfo("black_pyramid | Mummy card DROP!");
            ::black_pyramid_markCardDropped("misc.mummy_card");
            local card = this.new("scripts/items/misc/mummy_card_item");
            card.m.BossName = this.getName();
            local loot = this.getLootForTile(_killer, [card]);
            this.dropLoot(_tile, loot, false);
        }
    }

});
