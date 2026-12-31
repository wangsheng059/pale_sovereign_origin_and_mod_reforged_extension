this.fh_winter_noble_contract <- ::inherit("scripts/contracts/contract",{
    m={},
    function create()
    {
        this.contract.create();
        this.m.Type="contract.fh_winter_noble";
        this.m.Name="北境军务";
        this.m.TimeOut=::Time.getVirtualTimeF()+::World.getTime().SecondsPerDay*4;
        this.m.PaymentMult=1.0;
    }
    function onIsValid(){return this.isActive() || ::PaleSovereign.FH.winterValid(this);}
    function getSkulls(){return ::PaleSovereign.FH.WinterOffers[this.m.Flags.getAsInt("Kind")][1];}
    function buildText(text){return text;}
    function createStates()
    {
        this.m.States.push({ID="Running",function start(){},function update(){}});
    }
    function start()
    {
        this.m.IsStarted=true;
        this.setScreen(this.isActive()?"Detail":"Offer");
    }
    function describe()
    {
        local F=::PaleSovereign.FH,f=this.m.Flags, p=F.entity(f.getAsInt("Target"));
        local text=F.WinterOffers[f.getAsInt("Kind")][4];
        if (p!=null) text+="\n目标为"+p.getName()+"，距战团约 "+F.travelDist(p)+" 格。";
        if (f.getAsInt("HandIn")>0) text="目标已完成，前往委托家族任一据点领取报酬。";
        return "[img]gfx/ui/events/pale/fh_winter.jpg[/img]"+text+"\n酬劳 "+f.getAsInt("Pay")+" 克朗，限期 14 天。其他部队先行解决目标时按贡献结案。";
    }
    function takeOrder()
    {
        local F=::PaleSovereign.FH,f=this.m.Flags;
        if (::World.Contracts.getActiveContract()!=null || !F.winterValid(this)) return false;
        f.set("End",F.D.Day+14);f.set("Result",-1);f.set("Hours",0);f.set("Near",0);f.set("Last",-1);f.set("HandIn",0);
        this.m.TimeOut=::Time.getVirtualTimeF()+::World.getTime().SecondsPerDay*14;
        local p=F.entity(f.getAsInt("Target"));
        this.m.BulletpointsObjectives=[F.WinterOffers[f.getAsInt("Kind")][4],p.getName()+"，期限至第 "+f.getAsInt("End")+" 天"];
        this.setState("Running");
        ::World.Contracts.setActiveContract(this);
        if (this.isActive()) F.trackParty(p,"winter."+this.getID(),this.getName());
        return this.isActive();
    }
    function createScreens()
    {
        this.m.Screens.push({
            ID="Offer",Title="",Text="",Image="",List=[],ShowEmployer=true,ShowDifficulty=true,ShowPayment=true,
            Options=[
                {Text="接下这份军务。",function getResult(){return this.Contract.takeOrder()?0:"Gone";}},
                {Text="我再考虑一下。",function getResult(){return 0;}}
            ],
            function start(){this.Title=this.Contract.getName();this.Text=this.Contract.describe();}
        });
        this.m.Screens.push({
            ID="Gone",Title="军情已变",Text="任务已失效或战团另有约在身。",Image="",List=[],ShowEmployer=false,ShowDifficulty=false,ShowPayment=false,
            Options=[{Text="离开。",function getResult(){return 0;}}]
        });
        this.m.Screens.push({
            ID="Detail",Title="",Text="",Image="",List=[],ShowEmployer=false,ShowDifficulty=true,ShowPayment=true,
            Options=[{Text="继续履约。",function getResult(){return 0;}}],
            function start(){this.Title=this.Contract.getName();this.Text=this.Contract.describe();}
        });
    }
    function onActorKilled(a,killer,id)
    {
        if (!this.isActive() || a==null || killer==null || !killer.isAlliedWithPlayer()) return;
        local troop=a.getWorldTroop();
        if (troop!=null && "Party" in troop && troop.Party!=null && !::MSU.isNull(troop.Party) &&
            troop.Party.getID()==this.m.Flags.getAsInt("Target")) this.m.Flags.set("Joined",true);
    }
    function onClear()
    {
        local F=::PaleSovereign.FH;
        if (F.Enabled && !F.Loading && !F.Creating && this.m.Flags.has("Target"))
            F.clearFocus(this.m.Flags.getAsInt("Target"),"winter."+this.getID());
    }
    function onPrepareVariables(vars){}
});
