this.fr_goblin_court_fallen <- ::inherit("scripts/events/event", {
    m={ Ending="" },
    function create()
    {
        this.m.ID="event.fr_goblin_court_fallen";
        this.m.Title="王庭的最后一夜";
        this.m.Cooldown=0;
        this.m.IsSpecial=true;
        this.m.Screens.push({
            ID="A", Text="", Image="", List=[], Characters=[],
            Options=[{Text="", function getResult( _event ){ return 0; }}],
            function start( _event )
            {
                local ending=_event.m.Ending=="B"?1:0;
                local body=["火从王庭最底层的草棚烧起来，顺着绳梯和木栈道一路舔上山腹，把熏黑了几十年的岩壁重新烤得通红。地精像被烟呛出窝的老鼠，成群从石缝里往外钻，又成群倒在洞口。你的人踩着一地碎陶罐、啃剩的骨头和用头发拧成的绳子往里推进，每过一道弯，都要先拿长矛捅一捅头顶的暗处。\n\n国王的石座已经空了，座前只剩一摊被踩花的毒液。最深处的蝠棚里，铁钩上还挂着没来得及带走的皮鞍；蛛坑中的丝茧被热气一烘，噼啪作响，里头裹着的是谁，已经没法辨认。等最后一间石室也塌下来，山里忽然安静得出奇，连虫子都不叫了。一名老兵把沾满烟灰的水囊递给你，说他长这么大，头一回在夜里听不见地精的哨声。往后过路的商队或许能在这片林子里睡个安稳觉，只是要过很久，才会有人敢相信这件事。",
                    "你没有让人点火。王庭的哨塔、绳桥和蝠棚都还立着，只是再没有一个活着的地精守在上面。防腐师领着骷髅把尸首按大小分开，能用的码进盐桶，不能用的填进蛛坑；盗墓贼撬开国王的库房，一边清点一边抱怨这些绿皮连铜钉都要抢。山腹里回荡的不再是尖哨和咒骂，而是铁锹铲过石板的声音，一下接一下，从黄昏响到后半夜。\n\n午夜时分，两枚古代魂玉在石座前碎成粉末，幽绿的冷光顺着岩缝爬满整座洞窟。倒挂在穹顶上的枯瘦皮翼先是抖了抖，随后一对接一对地睁开了眼。它们没有叫，也不再需要吃喝，只是安静地转过头，等着你开口。尸妖王把那面沾血的王庭旗扯下来垫在脚下，换上了苍白的战旗。从今晚起，附近的村庄还会在夜里听见翼声，还会照旧钉死门窗，只是没有人知道，来的已经不是同一批东西了。"], replies=["能搬的都搬走，天亮前离开。","让它们飞。"];
                this.Text="[img]gfx/ui/events/pale/fh_"+::PaleSovereign.FH.storyArt("fallen_"+["a","b"][ending])+".jpg[/img]"+body[ending];
                this.Options[0].Text=replies[ending];
                ::PaleSovereign.FH.D.Court.Fallen="";
            }
        });
    }
    function onUpdateScore() {}
    function onPrepare() { this.m.Ending=::PaleSovereign.FH.D.Court.Outcome; }
    function onPrepareVariables( _vars ) {}
    function onDetermineStartScreen() { return "A"; }
    function onClear() {}
});
