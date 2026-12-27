this.fr_court_verdict <- ::inherit("scripts/events/event", {
    m={ Battle="" },
    function create()
    {
        this.m.ID="event.fr_court_verdict";
        this.m.Title="王座下的火把";
        this.m.Cooldown=0;
        this.m.IsSpecial=true;
        this.m.Screens.push({
            ID="A", Text="", Image="", List=[], Characters=[], Options=[],
            function start( _event )
            {
                local f=::PaleSovereign.FH, reason=f.neededForCourt();
                this.Text="[img]gfx/ui/events/pale/fh_fallen_b.jpg[/img]火把举到了草棚下，士兵们在等你发令。导师说，只要两枚古代魂玉、三十具防腐尸骸和四千克朗，他就能叫黑暗中的双翼重新听命。\n\n焚毁或改造都会永久关闭活体招募、兽棚、黑市和暗算，强攻战利品已经结清。";
                this.Options.clear();
                if (reason=="") this.Options.push({
                    Text="保留哨塔和兽棚，改造为暗夜骸蝠巢都。",
                    function getResult( e )
                    {
                        if (!::PaleSovereign.FH.decideCourt(true,e.m.Battle)) return "A";
                        return 0;
                    }
                });
                else this.Text+="\n\n[color=#ad3434]无法改造，"+reason+"。[/color]";
                this.Options.push({
                    Text="传令焚城。此处再不会有地精王庭。",
                    function getResult( e )
                    {
                        ::PaleSovereign.FH.D.Court.BurnRequested <- e.m.Battle;
                        return 0;
                    }
                });
            }
        });
    }
    function onUpdateScore() {}
    function onPrepare() { this.m.Battle=::PaleSovereign.FH.D.Court.LastBattle; }
    function onPrepareVariables( _vars ) {}
    function onDetermineStartScreen() { return "A"; }
    function onClear() {}
});
