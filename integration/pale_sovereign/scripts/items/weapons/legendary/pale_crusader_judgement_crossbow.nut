// Legendary Crusader Heavy Crossbow: 终焉审判银弩 (Guaranteed drop from Chief Witch Hunter Malcolm)
this.pale_crusader_judgement_crossbow <- ::inherit("scripts/items/weapons/heavy_crossbow", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 8
    },

    function create()
    {
        this.heavy_crossbow.create();
        this.m.ID = "weapon.pale_crusader_judgement_crossbow";
        this.m.Name = "终焉审判银弩";
        this.m.Description = "首席猎巫人马尔科姆一生猎杀无数巫师与异端所用的传奇圣银重弩。被其准星锁定的猎物，早已如同死人。";
        this.m.IconLarge = "pale/pc_judgement_crossbow_140.png";
        this.m.Icon = "pale/pc_judgement_crossbow_70.png";
        this.m.ArmamentIcon = "icon_pc_judgement_crossbow";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsIndestructible = true;
        this.m.Value = 15000;
        this.m.Condition = 100.0;
        this.m.ConditionMax = 100.0;
        this.m.RangeMin = 1;
        this.m.RangeMax = 7;
        this.m.RangeIdeal = 7;
        this.m.StaminaModifier = -14;
        this.m.RegularDamage = 80;
        this.m.RegularDamageMax = 102;
        this.m.DirectDamageMult = 0.80;
        this.m.ArmorDamageMult = 1.30;
        this.m.AdditionalAccuracy = 8;
        this.m.ChanceToHitHead = 10;
        this.m.Reach = 0;
    }

    // Callers probe with "isLoaded" in weapon, which cannot see an inherited method.
    function isLoaded() { return this.heavy_crossbow.isLoaded(); }

    function addSkill( _skill )
    {
        if (_skill != null && _skill.getID() == "actives.shoot_bolt")
            _skill.m.MaxRange = 7;
        this.heavy_crossbow.addSkill(_skill);
    }

    function onEquip()
    {
        this.heavy_crossbow.onEquip();
        local container = this.getContainer();
        local actor = container != null && !::MSU.isNull(container) ? container.getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.getSkills().hasSkill("actives.pale_crusader_indictment"))
        {
            local indict = ::new("scripts/skills/actives/pale_crusader_indictment_skill");
            indict.m.FromJudgementCrossbow = true;
            this.addSkill(indict);
        }
    }

    function getTooltip()
    {
        local ret = this.heavy_crossbow.getTooltip();
        local extra = [
            { icon = "ui/icons/vision.png", text = "有效射程提升至 [color=" + ::Const.UI.Color.PositiveValue + "]7[/color] 格" },
            { icon = "skills/pale_crusader_indictment.png", text = "解锁主动技能【诉罪】（0 行动点、10 疲劳、7 格，令目标近战防御 −15 / 远程防御 −15 持续 2 回合，每场限 2 次" + (this.m.IsPaleDesecrated ? "；堕圣反噬：额外 +12 疲劳并自损 4 点生命值" : "") + "）" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.heavy_crossbow.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.heavy_crossbow.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = 0;
    }

    function onSerialize( _out )
    {
        this.heavy_crossbow.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.heavy_crossbow.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
