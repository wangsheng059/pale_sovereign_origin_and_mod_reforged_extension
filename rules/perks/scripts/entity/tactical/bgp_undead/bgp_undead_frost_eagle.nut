// Necromancer raised undead solo flying beast: frost_eagle
// Preserves FatigueEffectMult = 1.0, IsWildFlyer solo flyer marker, grounded spawn pose (0 takeoff cooldown), and saddle-free undead tint.
this.bgp_undead_frost_eagle <- this.inherit("scripts/entity/tactical/enemies/frost_eagle", {
    m = {
        BGP_MinionName = "亡灵寒岭巨鹰"
    },

    function applyUndeadFlyerTint()
    {
        if (this.hasSprite("body"))
        {
            local sp = this.getSprite("body");
            sp.Saturation = 0.35;
            sp.Color = ::createColor("#b4ccd8");
        }
    }

    function applyFlyerVariant( _v )
    {
        this.frost_eagle.applyFlyerVariant(_v);
        this.applyUndeadFlyerTint();
    }

    function create()
    {
        this.frost_eagle.create();
        ::BGP.Necro.onMinionCreate(this);
        this.m.BloodType = ::Const.BloodType.Dark;
        this.getFlags().add("PaleForceStartGrounded");
    }

    function onInit()
    {
        this.frost_eagle.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.m.BaseProperties.FatigueEffectMult = 1.0;
        this.m.BaseProperties.Reach = 7;
        this.m.CurrentProperties = clone this.m.BaseProperties;
        this.applyUndeadFlyerTint();
    }

    function getLootForTile( _killer, _loot )
    {
        return [];
    }

    function onBeforeCombatResult()
    {
        // Raised solo beast never drops duplicate materials.
    }
});
