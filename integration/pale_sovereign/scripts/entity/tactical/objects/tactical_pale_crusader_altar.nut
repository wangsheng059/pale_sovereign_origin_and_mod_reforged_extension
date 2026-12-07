// Indestructible central Holy Fire Main Altar object on the "净世圣廷" tactical battlefield.
this.tactical_pale_crusader_altar <- ::inherit("scripts/entity/tactical/entity", {
    m = {},
    function getName()
    {
        return "圣火主祭坛";
    }

    function getDescription()
    {
        return "净世圣廷中央的不灭圣火祭坛，金红祝圣火焰在石座上熊熊燃烧。";
    }

    function onInit()
    {
        local bottom = this.addSprite("bottom");
        bottom.setBrush("tactical_pale_crusader_altar_bottom");
        local top = this.addSprite("top");
        top.setBrush("tactical_pale_crusader_altar_top");
        this.setSpriteOcclusion("top", 1, 2, -3);
        this.setBlockSight(false);
    }
});
