this.pale_evt_hyena_bone_pit_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID="event.pale_evt_hyena_bone_pit";
        this.m.Title="笑声里的碎骨堆";
        this.m.Cooldown=28.0*::World.getTime().SecondsPerDay;
        this.m.Banner="evt_mount_hyena_bones.jpg";
        this.initFlightScreens();
    }

    function candidates()
    {
        local M=this.mounts(), S=this.ps();
        if (M==null || !::World.Flags.has("Pale.RiderVictoryHour")) return [];
        local hours=S.worldHours()-::World.Flags.getAsInt("Pale.RiderVictoryHour");
        if (hours<0 || hours>36) return [];
        return this.collectOwnedMountRecords(@(r,b) M.Mounts[r.Mount].Family=="hyena");
    }

    function getMainText()
    {
        return "刚埋好的战死者旁边冒出一阵低低的笑声。有人摸了刀，有人攥紧护符。火把照过去，原来是%mountname%蹲在废甲堆里，前爪按着一根粗得出奇的腿骨。\n\n它咬碎骨头，吐出半枚银币。大伙一下子都不怕了。";
    }

    function onUpdateScore()
    {
        this.m.Score=0;
        if (this.inTownOrBusy()) return;
        local rows=this.candidates();
        if (!rows.len()) return;
        this.m.Score=this.mountTraitWeight(rows,["hyena_bully","living_glutton"],6);
    }

    function onPrepare()
    {
        this.m.Message="";
        this.m.Effects=[];
        local rows=this.candidates();
        local entry=this.preferredMount(rows,["hyena_bully","living_glutton"]);
        this.m.MountEntry=entry;
        this.m.Bro1=entry==null?null:entry.Rider;
        this.m.Bro2=null;
    }

    function addFlightOptions(options)
    {
        local _event=this,a=::World.Assets,entry=this.m.MountEntry;
        if (entry==null)
        {
            options.push({ Text="重新整队，继续前进。", function getResult(e){ return 0; } });
            return;
        }
        local dead=this.mounts().Mounts[entry.Record.Mount].Undead;
        if (dead?_event.ps().get("Reserve")>=1:a.getFood()>=5)
            options.push({
                Text="找根重骨练练它的咬口。"+(dead?"（1 防腐尸骸）":"（5 食物）"),
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    if (dead) _event.addAsset("reserve",-1); else _event.takeFood(5);
                    _event.trainMount(["hyena_bully"],["hyena_bone_jaw","hyena_greedy_feast"],50);
                    _event.m.Message="你把骨头裹进厚牛皮里，悬在树梢下。它反复扑咬，直到把绷紧的皮绳咬成两段，才满意地趴了下去。";
                    return "B";
                }
            });
        if (true)
            options.push({
                Text="把火把举高些，看看还有什么。",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.addAsset("money",::Math.rand(100,170));
                    _event.addAsset("tools",5);
                    _event.trainMount([],["hyena_blood_laugh"],40);
                    _event.m.Message="破护膝下面压着一只钱袋。等你把钱分好，鬣狗嘴里的咯咯声已经引来了半个营地的人。";
                    return "B";
                }
            });
        if (true)
            options.push({
                Text="把它牵回拴桩，让大家睡个好觉。",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.addMoodAllLiving(0.5,"营外的怪笑终于停了");
                    _event.addXP(_event.m.Bro1,100);
                    _event.m.Message="你把火把凑近地面，那双闪着光的眼睛便跟着火苗往回走。没了笑声，值夜的人终于肯离开篝火了。";
                    return "B";
                }
            });
    }
});
