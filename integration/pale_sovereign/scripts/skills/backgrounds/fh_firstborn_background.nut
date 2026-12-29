this.fh_firstborn_background <- ::inherit("scripts/skills/backgrounds/barbarian_background",{
    m={},
    function create()
    {
        this.barbarian_background.create();
        this.m.Name="野蛮人先裔";
        this.m.ID="background.fh_firstborn";
        this.m.DailyCost=28;
        this.m.BackgroundDescription="他在冰河尽头长大，至今仍记得第一位族长教给他的战歌。";
    }
});
