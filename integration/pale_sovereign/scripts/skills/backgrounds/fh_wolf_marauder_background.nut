this.fh_wolf_marauder_background <- ::inherit("scripts/skills/backgrounds/barbarian_background",{
    m={},
    function create()
    {
        this.barbarian_background.create();
        this.m.Name="恐狼掠夺者";
        this.m.ID="background.fh_wolf_marauder";
        this.m.DailyCost=18;
        this.m.BackgroundDescription="他在雪地里认得每一道足印。狼群会在他吹响骨哨时停下争食。";
    }
});
