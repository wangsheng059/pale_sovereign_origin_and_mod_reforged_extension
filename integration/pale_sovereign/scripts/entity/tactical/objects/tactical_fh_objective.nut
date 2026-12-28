this.tactical_fh_objective <- ::inherit("scripts/entity/tactical/entity",{
    m={Label="",Hint=""},
    function getName() { return this.m.Label; }
    function getDescription() { return "相邻时可使用「破坏工事」。"+this.m.Hint; }
    function onInit() { this.addSprite("body"); this.setBlockSight(false); }
    function configure(label,hint,brush)
    {
        this.m.Label=label; this.m.Hint=hint;
        this.getSprite("body").setBrush(brush);
        if (brush.find("faction_banner_")==0) this.addSprite("shaft").setBrush("faction_banner_shaft");
        if (brush=="tactical_pale_crusader_altar_bottom") this.addSprite("top").setBrush("tactical_pale_crusader_altar_top");
    }
});
