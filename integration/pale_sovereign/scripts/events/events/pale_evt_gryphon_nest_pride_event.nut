this.pale_evt_gryphon_nest_pride_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID="event.pale_evt_gryphon_nest_pride";
        this.m.Title="狮鹫嫌鞍";
        this.m.Cooldown=32.0*::World.getTime().SecondsPerDay;
        this.m.Banner="evt_mount_gryphon_pride.jpg";
        this.initFlightScreens();
    }

    function spareSaddle(rec)
    {
        local M=this.mounts();
        foreach(e in M.Content.stashArmorItems()) if (M.checkArmor(rec.Mount,e.Record.Armor)==null) return e;
        return null;
    }
    function candidates()
    {
        local M=this.mounts(), ev=this;
        if (M==null || !this.flightEnabled()) return [];
        return this.collectOwnedMountRecords(@(r,b) M.Mounts[r.Mount].Family=="gryphon" &&
            ((r.Armor!="" && r.Armor in M.Armors && M.checkArmor(r.Mount,r.Armor)==null) || ev.spareSaddle(r)!=null));
    }

    function getMainText()
    {
        return "鞍架翻在地上，翅根下那块浸透兽汗的皮垫被扯得粉碎。%mountname%正站在一堆破烂中间，用钩喙耐心地拔掉最后一颗铜钉。\n\n马夫拎起一边的翼鞍，掂了两下。两边的重量足足差了一柄短剑。这一宿要是还睡得成觉，就得先想个法子。";
    }

    function onUpdateScore()
    {
        this.m.Score=0;
        if (this.inTownOrBusy()) return;
        local rows=this.candidates();
        if (!rows.len()) return;
        this.m.Score=this.mountTraitWeight(rows,["gryphon_heavy_frame","pegasus_delicate"],7);
    }

    function onPrepare()
    {
        this.m.Message="";
        this.m.Effects=[];
        local rows=this.candidates();
        local entry=this.preferredMount(rows,["gryphon_heavy_frame","pegasus_delicate"]);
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
        if (a.getArmorParts()>=8 && a.getMoney()>=80)
            options.push({
                Text="拆下鞍板重排配重，换一块厚衬。（8 工具、80 克朗）",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    local e=_event.m.MountEntry, M=_event.mounts();
                    _event.addAsset("tools",-8);
                    _event.addAsset("money",-80);
                    if (e.Record.Armor!="") _event.repairSingleMountAndArmor(e,0,999);
                    else
                    {
                        local spare=_event.spareSaddle(e.Record);
                        if (spare!=null)
                        {
                            spare.Record.Val=M.Armors[spare.Record.Armor].Armor;
                            spare.Item.setRecord(spare.Record);
                        }
                    }
                    _event.trainMount(["gryphon_heavy_frame"],["gryphon_armor_bearer"],50);
                    _event.m.Message="新衬垫缝好，狮鹫终于肯拢住双翼。马夫把两只空水桶挂在鞍架两侧，横木稳稳当当地停在了正中。翼鞍已经修好。";
                    return "B";
                }
            });
        if (dead?_event.ps().get("Reserve")>=1:a.getFood()>=6)
            options.push({
                Text="解开脚绊，让它去山谷里扑猎。"+(dead?"（1 防腐尸骸）":"（6 食物）"),
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    if (dead) _event.addAsset("reserve",-1); else _event.takeFood(6);
                    _event.addXP(_event.m.Bro1,150);
                    _event.trainMount([],["gryphon_king_aura","gryphon_giant_slayer"],50);
                    _event.m.Message="一阵扑翅声越过山脊，随后谷底传来一声惨叫。它回来时颈羽高高竖着，先前那副坏脾气早已无影无踪。";
                    return "B";
                }
            });
        if (true)
            options.push({
                Text="让骑手按住它，慢慢勒好鞍带。",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    if (_event.m.Bro1!=null) _event.addStat(_event.m.Bro1,"Bravery",1);
                    _event.m.Message="你让人蒙住它的眼睛，一孔一孔地收紧皮带。最后一个扣眼扣上时，连最胆大的老兵都长长地出了口气。";
                    return "B";
                }
            });
    }
});
