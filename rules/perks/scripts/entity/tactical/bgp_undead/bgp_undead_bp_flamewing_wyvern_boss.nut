// Necromancer raised undead solo flying beast: bp_flamewing_wyvern_boss
// Preserves FatigueEffectMult = 1.0, IsWildFlyer solo flyer marker, grounded spawn pose (0 takeoff cooldown), and saddle-free undead tint.
this.bgp_undead_bp_flamewing_wyvern_boss <- this.inherit("scripts/entity/tactical/enemies/bp_flamewing_wyvern_boss", {
    m = {
        BGP_MinionName = "亡灵炎翼双足飞龙"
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
        this.bp_flamewing_wyvern_boss.applyFlyerVariant(_v);
        this.applyUndeadFlyerTint();
    }

    function create()
    {
        this.bp_flamewing_wyvern_boss.create();
        ::BGP.Necro.onMinionCreate(this);
        this.m.BloodType = ::Const.BloodType.Dark;
        this.getFlags().add("PaleForceStartGrounded");
    }

    function onInit()
    {
        this.bp_flamewing_wyvern_boss.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.m.BaseProperties.FatigueEffectMult = 1.0;
        this.m.BaseProperties.Reach = 11;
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
