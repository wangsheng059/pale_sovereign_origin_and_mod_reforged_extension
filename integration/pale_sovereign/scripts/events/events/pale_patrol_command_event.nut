this.pale_patrol_command_event <- ::inherit("scripts/events/event", {
    m = {
        NearTown = null,
        ResultText = ""
    },

    function create()
    {
        this.m.ID = "event.pale_patrol_command";
        this.m.IsSpecial = true;
        this.m.Title = "古堡军令";
        this.m.Cooldown = 0;

        this.m.Screens.push({
            ID = "Command",
            Text = "",
            Image = "",
            Banner = "",
            List = [],
            Characters = [],
            Options = [],
            function start( _event )
            {
                this.Options = [];
                this.List = [];
                this.Banner = "ui/banners/" + ::World.Assets.getBanner() + "s.png";
                ::PaleSovereign.buildPatrolCommandScreen(this, _event);
            }
        });

        this.m.Screens.push({
            ID = "Result",
            Text = "",
            Image = "",
            Banner = "",
            List = [],
            Characters = [],
            Options = [
                {
                    Text = "传令毕。",
                    function getResult( _event )
                    {
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                this.Banner = "ui/banners/" + ::World.Assets.getBanner() + "s.png";
                this.Text = "[img]gfx/ui/events/pale/fort_court.jpg[/img]" + _event.m.ResultText;
            }
        });
    }

    function onDetermineStartScreen()
    {
        return "Command";
    }

    function onUpdateScore()
    {
    }
});
