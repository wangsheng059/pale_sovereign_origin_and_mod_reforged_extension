this.fh_ironbreaker_background <- ::inherit("scripts/skills/backgrounds/barbarian_background",{
    m={},
    function create()
    {
        this.barbarian_background.create();
        this.m.Name="北地破铁者";
        this.m.ID="background.fh_ironbreaker";
        this.m.BackgroundDescription="他在雪原上劈开过无数盾墙，熟悉长柄重锤的平衡。";
    }
});
