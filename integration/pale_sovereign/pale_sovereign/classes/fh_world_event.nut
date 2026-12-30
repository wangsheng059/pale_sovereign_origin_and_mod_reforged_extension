this.fh_world_event <- ::inherit("scripts/events/event", {
    m={ FH_Key="", FH_Link=null, FH_Message="" },
    function create()
    {
        this.m.Title=::PaleSovereign.FH.Stories[this.m.FH_Key].Name;
        this.m.IsSpecial=this.m.FH_Key.slice(0,1)=="C";
        this.m.Cooldown=(this.m.IsSpecial?0:this.m.FH_Key=="E3"?14:20)*::World.getTime().SecondsPerDay;
        this.m.Screens.push({
            ID="A", Text="", Image="", Characters=[], List=[], Options=[],
            function start( e )
            {
                local f=::PaleSovereign.FH, k=e.m.FH_Key, link=e.m.FH_Link, spec=f.Stories[k];
                local body=spec.Body;
                if (k=="E6" && link!=null)
                {
                    local home=f.getHub(link.Home);
                    body+="\n\n委托人　"+home.Name+"的内应\n目标　"+link.TargetName+(link.Cargo==""?"（接下后出发，限期十天）":"（已在路上，须在送达或归队前截获）");
                }
                if (k=="E10" && link!=null)
                    body=f.purgeName(link)+"告急！"+link.TargetName+"正在赶往分巢。\n\n"+body;
                if (k=="E5")
                {
                    local home=link==null?null:f.getHub(link.Home);
                    body=::MSU.String.replace(body,"{citadel}",home!=null?home.Name:"北方主堡");
                }
                this.Text="[img]gfx/ui/events/pale/fh_"+f.storyArt(spec.Art)+".jpg[/img]"+body;
                this.Options.clear();
                if (link!=null)
                {
                    foreach (index,caption in spec.Options)
                    {
                        local decision=index;
                        local reason=f.storyBlock(link,decision);
                        if (reason=="hidden") continue;
                        if (reason!="")
                        {
                            this.Text+="\n\n[color=#a03020]"+caption+"　"+reason+"[/color]";
                            continue;
                        }
                        local label=f.storyLabel(link,decision,caption);
                        this.Options.push({
                            Text=label,
                            function getResult( event )
                            {
                                local output=f.storyChoice(event.m.FH_Link,decision);
                                if (output=="") return 0;
                                event.m.FH_Message=output;
                                return "Result";
                            }
                        });
                    }
                }
                if (this.Options.len()==0)
                {
                    this.Text+="\n\n"+f.storyGone(k);
                    this.Options.push({Text="折起信笺，继续赶路。",function getResult(e){return 0;}});
                }
            }
        });
        this.m.Screens.push({
            ID="Result", Text="", Image="", Characters=[], List=[],
            Options=[{Text="收拾行装。",function getResult(e){return 0;}}],
            function start( e )
            {
                local spec=::PaleSovereign.FH.Stories[e.m.FH_Key];
                this.Text="[img]gfx/ui/events/pale/fh_"+::PaleSovereign.FH.storyArt(spec.Art)+".jpg[/img]"+e.m.FH_Message;
            }
        });
    }
    function onUpdateScore()
    {
        this.m.Score=0;
        if (::PaleSovereign.FH.Ready && !this.m.IsSpecial) this.m.Score=::PaleSovereign.FH.storyScore(this.m.FH_Key);
    }
    function onPrepare()
    {
        this.m.FH_Link=::PaleSovereign.FH.beginStory(this.m.FH_Key);
    }
    function onDetermineStartScreen(){ return "A"; }
    function onPrepareVariables( vars ){}
    function onClear(){ this.m.FH_Link=null; this.m.FH_Message=""; }
});
