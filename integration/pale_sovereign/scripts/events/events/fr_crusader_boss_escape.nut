this.fr_crusader_boss_escape <- ::inherit("scripts/events/event", {
    m = { Notice=null },
    function create()
    {
        this.m.ID="event.fr_crusader_boss_escape";
        this.m.Title="逃回圣廷的人";
        this.m.Cooldown=0;
        this.m.IsSpecial=true;
        this.m.Screens.push({
            ID="A", Text="", Image="", List=[], Characters=[],
            Options=[{Text="",function getResult( _event ){ return 0; }}],
            function start( _event )
            {
                local n=_event.m.Notice;
                local index=n.Victor!="player"?2:n.Role=="grandmaster"?0:1;
                local body=["最后一面金红十字旗歪倒在血泥里，你的人正挨个翻检尸首，却迟迟没人喊出那个名字。方才分明有人亲眼看见，圣廷大团长瓦勒里安胸口挨了一记重创，整个人从鞍上栽了下去，连那柄巨剑都脱了手。可他倒下的地方如今只剩一摊发黑的血、几片被踩碎的金白甲叶，和一道拖向远处的深深痕迹。\n\n一名还剩半口气的圣殿侍从靠在断旗杆上，咧开满是血沫的嘴笑了。他说大团长的亲卫早就立过誓，宁可一队人全死在这里，也要把他连人带剑抢回净世圣廷；随军牧师会用圣油封住他的伤口，主祭坛的圣火会让他重新站起来。你派出的骑手追了好几里地，只带回一块浸透血的白披风。地上没有他的剑，没有他的甲，更没有他的头颅。这一仗你赢了，可瓦勒里安还活着；想让他真正倒下，只能去圣廷的高墙后面找他。",
                    "厮杀声歇下来之后，风里只剩伤马的喘息。猎巫人的黑皮帽散落了一地，却没有一顶带着那副秘银鹰喙面具。几名老兵赌咒说，他们亲手把首席猎巫人马尔科姆逼到了一辆翻倒的辎重车跟前，有人的矛尖还捅穿了他的风衣；可就在那时，一罐刺鼻的白烟在他脚边炸开，等烟散去，车后头只剩半截折断的矛杆和几滴还温热的血。\n\n斥候顺着血迹追到一处洼地，发现那里早就钉好了拴马桩，几匹快马的蹄印径直朝着净世圣廷的方向去了。此人一辈子都在追猎别人，自然也最清楚该怎么从猎手眼皮底下脱身。他那把圣银重弩、那身秘银风衣，连一支弩箭都没给你留下。被俘的审判侍从闭着眼念完祷词，才慢悠悠补了一句：首席大人记性很好，今天在场的每一张脸，他回到圣廷之后都会画下来。",
                    "路上，一名风尘仆仆的行商凑到你的队伍旁讨水喝，拿一条新鲜消息抵了账。他说前不久刚有一场恶仗，净世圣教军的一支巡边队伍撞上了%rival%，双方从午后杀到天黑，金红十字旗倒了一地，随行的圣教军几乎没有活着走出来的。可怪就怪在，带队的%boss%并不在死人堆里。\n\n行商压低声音比划着：打扫战场的人把尸首翻了三遍，别说人头，连他身上的一片甲、一件兵器都没找着。有个装死逃过一劫的马夫后来说漏了嘴，说%boss%中途就被亲卫架上快马，一路护着往净世圣廷去了，后头的人全是拿命替他断路。得胜的那一边白高兴一场，只捡到些寻常军械。往后若有人拍着胸脯说亲手砍下了%boss%的脑袋，你大可不必当真，他这会儿多半正躺在圣廷的圣火旁边养伤。"], replies=["迟早要去圣廷找他把账算清。","让他画。下回见面，换我们去敲他的门。","给他添碗水，继续赶路。"];
                this.Text="[img]gfx/ui/events/pale/fh_escape_"+["a","b","c"][index]+".jpg[/img]"+body[index];
                this.Options[0].Text=replies[index];
            }
        });
    }
    function onUpdateScore() {}
    function onPrepare() { this.m.Notice=::PaleSovereign.FH.Escape; }
    function onPrepareVariables( _vars )
    {
        _vars.push(["boss",this.m.Notice.Name]);
        _vars.push(["rival",this.m.Notice.Victor]);
    }
    function onDetermineStartScreen() { return "A"; }
    function onClear() { this.m.Notice=null; }
});
