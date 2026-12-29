this.fh_frontier_stories <- ::inherit("scripts/events/event",{
    m={StoryID=""},
    function create()
    {
        this.m.ID="event.fh_frontier_stories";
        this.m.Cooldown=0;
        this.m.Title="战区军报";
        this.m.Screens.push({ID="A",Text="",Image="",Banner="",List=[],Characters=[],Options=[],
            function start(e)
            {
                local F=::PaleSovereign.FH,v=F.nextFrontStory();
                this.Options.clear();
                if (v==null)
                {
                    this.Text="斥候已经带来了更新的消息。";
                    this.Options.push({Text="收起军报。",function getResult(_e){return 0;}});
                    return;
                }
                local data=F.StoryFront[v.Key];
                e.m.StoryID=v.ID;
                e.m.Title=data[0];
                this.Text="[img]gfx/ui/events/pale/fh_"+data[1]+".jpg[/img]"+data[2];
                foreach (row in F.frontStoryOptions(v))
                {
                    local key=row[1];
                    this.Options.push({Text=row[0],function getResult(_e)
                    {
                        ::PaleSovereign.FH.frontStoryResolve(_e.m.StoryID,key);
                        return 0;
                    }});
                }
            }
        });
    }
    function onPrepare()
    {
        local f=::PaleSovereign.FH,v=f.nextFrontStory();
        if (v!=null) this.m.Title=f.StoryFront[v.Key][0];
    }
    function onDetermineStartScreen() {return "A";}
    function onUpdateScore(){this.m.Score=0;}
});
