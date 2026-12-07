// Post-First-Crisis Edict Event: 《净世讨伐敕令》 (529-537 chars dynamic crisis-branched text + Options A/B)
this.pale_crusader_inquisition_event <- ::inherit("scripts/events/event", {
    m = {},
    function create()
    {
        this.m.ID = "event.pale_crusader_inquisition";
        this.m.Title = "净世讨伐敕令";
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
                    Text = "派斥候暗中盯紧他们的来路，摸清圣教军总部的方位。",
                    function getResult( _event )
                    {
                        ::PaleSovereign.applyCrusaderEdictChoice(true);
                        return 0;
                    }
                },
                {
                    Text = "让他们来吧——传令全军磨利兵器，准备迎战。",
                    function getResult( _event )
                    {
                        ::PaleSovereign.applyCrusaderEdictChoice(false);
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                this.Text = ::PaleSovereign.buildCrusaderEdictText();
                this.List = [];
            }
        });
    }

    function onUpdateScore() {}
    function onPrepare() {}
    function onPrepareVariables( _vars ) {}
    function onDetermineStartScreen() { return "A"; }
    function onClear() {}
});
