// Central holy fire. Only managed assaults grant the sabotage action.
this.tactical_pale_crusader_altar <- ::inherit("scripts/entity/tactical/entity", {
    m = {},
    function getName()
    {
        return "圣火主祭坛";
    }

    function getDescription()
    {
        return "净世圣廷中央的圣火主祭坛。摧毁后圣域失去对亡灵的额外伤害，其他庇护依然有效。";
    }

    function onInit()
    {
        this.addSprite("body").setBrush("fh_altar");
        this.setBlockSight(false);
    }
});
