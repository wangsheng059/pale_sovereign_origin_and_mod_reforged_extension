// Named Consecrated Crusader weapon: named_pale_crusader_inquisitor_crossbow
this.named_pale_crusader_inquisitor_crossbow <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 8,
        IsLoaded = true
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "weapon.named_pale_crusader_inquisitor_crossbow";
        this.m.NameList = ["断罪圣银劲弩", "猎巫处刑官重弩", "审判银矢弩", "焚邪远射劲弩"];
        this.m.Description = "经圣廷大匠与枢机主教联手祝圣的传世名器，工艺与杀伤力皆臻化境。";
        this.m.Value = 8600;
        this.m.BaseItemScript = "scripts/items/weapons/pale_crusader_inquisitor_crossbow";
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.IconLarge = "pale/pc_inquisitor_crossbow_140.png";
        this.m.Icon = "pale/pc_inquisitor_crossbow_70.png";
        this.m.ArmamentIcon = "icon_pc_inquisitor_crossbow";
    }

    function isLoaded() { return this.m.IsLoaded; }
    function setLoaded( _l ) { this.m.IsLoaded = _l; }
    function getAmmoID() { return "ammo.bolts"; }
    function onCombatFinished() { this.named_weapon.onCombatFinished(); this.m.IsLoaded = true; }
    function onEquip()
    {
        this.named_weapon.onEquip();
        local c = this.getContainer();
        local a = c != null && !::MSU.isNull(c) ? c.getActor() : null;
        if (!this.m.IsLoaded && (a == null || ::MSU.isNull(a) || !a.getSkills().hasSkill("actives.reload_bolt")))
            this.addSkill(::new("scripts/skills/actives/reload_bolt"));
    }

    function onUnequip()
    {
        local c = this.getContainer();
        local a = c != null && !::MSU.isNull(c) ? c.getActor() : null;
        if (a != null && !::MSU.isNull(a) && a.getSkills() != null)
            a.getSkills().removeByID("actives.reload_bolt");
        this.named_weapon.onUnequip();
    }

    function addSkill( _skill )
    {
        if (_skill != null && _skill.getID() == "actives.shoot_bolt" && this.m.RangeMax > 6)
            _skill.m.MaxRange = this.m.RangeMax;
        this.named_weapon.addSkill(_skill);
    }

    function getTooltip()
    {
        local ret = this.named_weapon.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.named_weapon.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.named_weapon.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.named_weapon.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.named_weapon.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
