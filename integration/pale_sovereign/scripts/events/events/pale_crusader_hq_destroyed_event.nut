// Legendary HQ Destroyed Event: 《圣火熄灭，苍白升旗》 (394 chars finalized prose + Stage 2 transition)
this.pale_crusader_hq_destroyed_event <- ::inherit("scripts/events/event", {
    m = {},
    function create()
    {
        this.m.ID = "event.location.pale_crusader_hq_destroyed";
        this.m.Title = "圣火熄灭，苍白升旗";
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
                    Text = "拔营起行——圣火已熄，白骨终将统治诸邦。",
                    function getResult( _event )
                    {
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                ::PaleSovereign.onCrusaderHQDestroyedSettlement();
                local body = ::PaleSovereign.CrusaderHQWinBody;
                // Other origins find no Soul Jade in the vault.
                if (!::PaleSovereign.isActive())
                    body = ::MSU.String.replace(body, "，以及封存着精纯魂光的古代魂玉", "");
                this.Text = "[img]gfx/ui/events/pale/crusader_hq_win.jpg[/img]" + body;
            }
        });
    }

    function onUpdateScore() {}
    function onPrepare() {}
    function onPrepareVariables( _vars ) {}
    function onDetermineStartScreen() { return "A"; }
    function onClear() {}
});
