this.fh_frontier_verdict <- ::inherit("scripts/events/event",{
    m={Hub="",Battle=""},
    function create()
    {
        this.m.ID="event.fh_frontier_verdict";
        this.m.Title="倒下的旗帜";
        this.m.Cooldown=0;
        this.m.Screens.push({ID="A",Text="",Image="",Banner="",List=[],Characters=[], Options=[
            {Text="",function getResult(e) {::PaleSovereign.FH.decideFrontier(e.m.Hub,e.m.Battle,true);return 0;}},
            {Text="带走库银，把这座据点烧成废墟。",function getResult(e) {::PaleSovereign.FH.decideFrontier(e.m.Hub,e.m.Battle,false);return 0;}}
        ],
        function start(e)
        {
            local F=::PaleSovereign.FH,h=F.getHub(e.m.Hub);
            if (h==null) return;
            local role=F.Frontiers[h.Kind][6], label=::PaleSovereign.ConquestSpecs[role].Label;
            local art=h.Kind=="undead"?"veteran":h.Kind=="barbarian"?"winter":"orc_return";
            this.Text="[img]gfx/ui/events/pale/fh_"+art+".jpg[/img]"+h.Name+"的最后一面战旗垂进泥里。门栓从里面卸下来了，一串沉重的钥匙落进你的掌心。留下守军，导师便能把这里改造成"+label+"。若只想要库银，现在就可以举起火把。";
            this.Options[0].Text="保留据点，改造为"+label+"。";
        }});
    }
    function onUpdateScore() {this.m.Score=0;}
    function onPrepare()
    {
        local h=::PaleSovereign.FH.pendingFrontier();
        if (h!=null) {this.m.Hub=h.UID;this.m.Battle=h.Verdict;}
    }
    function onDetermineStartScreen(){return "A";}
});
