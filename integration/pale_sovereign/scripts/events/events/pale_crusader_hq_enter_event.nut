// Legendary HQ Enter Event: 《净世圣廷之门》 (404 chars finalized prose)
this.pale_crusader_hq_enter_event <- ::inherit("scripts/events/event", {
    m = {},
    function create()
    {
        this.m.ID = "event.location.pale_crusader_hq_enter";
        this.m.Title = "净世圣廷之门";
        this.m.Cooldown = 999999.0 * ::World.getTime().SecondsPerDay;
        this.m.IsSpecial = true;
        this.m.Screens.push({
            ID = "A",
            Text = "",
            Image = "",
            List = [],
            Characters = [],
            Options = [
                {
                    Text = "列阵强攻，踏碎这座圣殿！",
                    function getResult( _event )
                    {
                        local loc = ::World.State.getLastLocation();
                        if (loc != null)
                        {
                            loc.setAttackable(true);
                            local fac = ::PaleSovereign.getCrusaderFaction();
                            if (fac != null)
                                loc.setFaction(fac.getID());
                        }
                        ::World.Events.showCombatDialog(true, false, true);
                        return 0;
                    }
                },
                {
                    Text = "暂且退去，待整备妥当再来。",
                    function getResult( _event )
                    {
                        ::World.State.setPause(true);
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                this.Text = "[img]gfx/ui/events/pale/crusader_hq_enter.jpg[/img]" + ::PaleSovereign.CrusaderHQEnterBody;
            }
        });
    }

    function onUpdateScore() {}
    function onPrepare() {}
    function onPrepareVariables( _vars ) {}
    function onDetermineStartScreen() { return "A"; }
    function onClear() {}
});
