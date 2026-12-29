this.hsc_front_event <- ::inherit("scripts/events/event",{
    m={Key="",Focus="",Tribe=""},
    function create()
    {
        local H=::HumanSlaveCapture,f=H.FrontStories[this.m.Key];
        this.m.ID="event.hsc_front_"+this.m.Key;
        this.m.Title=f[0];
        this.m.Cooldown=::World.getTime().SecondsPerDay*(this.m.Key=="rescue"?10.0:3.0);
        this.m.Screens.push({ID="A",Text="",Image="",List=[],Characters=[],Options=[],
            function start(e) { ::HumanSlaveCapture.prepareStory(e,this); }
        });
        H.provideResolution(this);
        H.provideFrontOutcome(this);
    }
    function onDetermineStartScreen() {return "A";}
    function onUpdateScore() {this.m.Score=::HumanSlaveCapture.frontScore(this.m.Key);}
    function onClear() {this.m.Focus="";this.m.Tribe="";}
});
