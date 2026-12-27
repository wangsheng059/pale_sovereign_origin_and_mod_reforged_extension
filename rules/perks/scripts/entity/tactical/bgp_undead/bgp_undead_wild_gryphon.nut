// Necromancer raised undead solo flying beast: wild_gryphon
// Preserves FatigueEffectMult = 1.0, IsWildFlyer solo flyer marker, grounded spawn pose (0 takeoff cooldown), and saddle-free undead tint.
this.bgp_undead_wild_gryphon <- this.inherit("scripts/entity/tactical/enemies/wild_gryphon", {
    m = {
        BGP_MinionName = "亡灵狮鹫"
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
        this.wild_gryphon.applyFlyerVariant(_v);
        this.applyUndeadFlyerTint();
    }

    function create()
    {
        this.wild_gryphon.create();
        ::BGP.Necro.onMinionCreate(this);
        this.m.BloodType = ::Const.BloodType.Dark;
        this.getFlags().add("PaleForceStartGrounded");
    }

    function onInit()
    {
        this.wild_gryphon.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.m.BaseProperties.FatigueEffectMult = 1.0;
        this.m.BaseProperties.Reach = 9;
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
