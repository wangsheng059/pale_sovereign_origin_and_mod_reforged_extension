// Taxidermist Shield #7: (+20 MDef / +26 RDef, 74 durability, -18 fatigue, fire/ground-fire/flaming-arrow burn immune, +3 Resolve in Shieldwall)
this.flamewing_wyvern_shield <- ::inherit("scripts/items/shields/shield", {
    m = {},

    function create()
    {
        this.shield.create();
        this.m.ID = "shield.flamewing_wyvern_shield";
        this.m.Name = "炎翼龙鳞大盾";
        this.m.Description = "以黑色金字塔炎翼双足飞龙焦红不灭的胸骨为龙骨、外覆赤鳞重甲锻成的巨型塔盾。烈火与燃烧箭簇撞在盾面上如泥牛入海，架起盾墙时更令持盾者稳如山岳。";
        this.m.AddGenericSkill = true;
        this.m.ShowOnCharacter = true;
        this.m.Value = 4800;
        this.m.MeleeDefense = 20;
        this.m.RangedDefense = 26;
        this.m.StaminaModifier = -18;
        this.m.Condition = 74;
        this.m.ConditionMax = 74;
        this.m.ReachIgnore = 3;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Sprite = "shield_flamewing_wyvern_shield_" + v;
        this.m.SpriteDamaged = "shield_flamewing_wyvern_shield_" + v + "_damaged";
        this.m.ShieldDecal = "shield_flamewing_wyvern_shield_" + v + "_destroyed";
        this.m.IconLarge = "shields/inventory_flamewing_wyvern_shield_" + v + ".png";
        this.m.Icon = "shields/icon_flamewing_wyvern_shield_" + v + ".png";
    }

    function getTooltip()
    {
        local result = this.shield.getTooltip();
        result.push({
            id = 15,
            type = "text",
            icon = "ui/icons/special.png",
            text = "免疫火焰与燃烧地形伤害，不受【燃烧箭】附加灼烧"
        });
        result.push({
            id = 16,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = "架起【盾墙】时额外 " + ::MSU.Text.colorPositive("+3") + " 决心"
        });
        return result;
    }

    function onEquip()
    {
        this.shield.onEquip();
        this.addSkill(::new("scripts/skills/actives/shieldwall"));
        this.addSkill(::new("scripts/skills/actives/knock_back"));
    }

    function setCondition( _a )
    {
        local repairState = this.getCondition() > 0;
        this.shield.setCondition(_a);
        if (repairState == (this.getCondition() > 0) || !this.isEquipped()) return;
        local bag = this.getContainer();
        if (bag == null) return;
        local owner = bag.getActor();
        if (owner != null && !::MSU.isNull(owner)) owner.getSkills().update();
    }

    function onUpdateProperties( _properties )
    {
        this.shield.onUpdateProperties(_properties);
        if (this.getCondition() <= 0) return;
        _properties.IsImmuneToFire = true;

        local container = this.getContainer();
        if (container != null)
        {
            local actor = container.getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.getSkills().hasSkill("effects.shieldwall"))
            {
                _properties.Bravery += 3;
            }
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.shield.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        if (this.getCondition() <= 0) return;
        if (_skill != null)
        {
            local sid = _skill.getID();
            if (sid.find("acid") != null || sid.find("holy_water") != null)
                return;
            if (sid == "actives.rf_flaming_arrows" || sid == "actives.flaming_arrows")
            {
                if (_hitInfo != null)
                {
                    if (_hitInfo.Injuries == ::Const.Injury.BurningAndPiercingBody)
                        _hitInfo.Injuries = ::Const.Injury.PiercingBody;
                    else if (_hitInfo.Injuries == ::Const.Injury.BurningAndPiercingHead)
                        _hitInfo.Injuries = ::Const.Injury.PiercingHead;
                }
                return;
            }
        }

        if (::Elemental.enabled()) return;
        if (_hitInfo != null)
        {
            local pureFire = _hitInfo.DamageType == ::Const.Damage.DamageType.Burning
                || _hitInfo.Injuries == ::Const.Injury.BurningBody
                || _hitInfo.Injuries == ::Const.Injury.BurningHead;
            if (pureFire)
            {
                _properties.DamageReceivedTotalMult = 0.0;
            }
        }
    }
});
