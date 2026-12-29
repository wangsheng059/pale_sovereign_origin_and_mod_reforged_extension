this.fh_frontier_commission <- ::inherit("scripts/contracts/contract", {
    m={ FH_Key="",Title="" },
    function create()
    {
        this.contract.create();
        local spec=::PaleSovereign.FH.FrontSpecs[this.m.FH_Key];
        this.m.Type="contract."+spec.Script;
        this.m.Title=spec.Name;
        this.m.Name=spec.Name;
        this.m.TimeOut=::Time.getVirtualTimeF()+::World.getTime().SecondsPerDay*spec.Days;
        this.m.PaymentMult=1.0;
    }
    function getBanner()
    {
        local s=this.m.Home;
        if (s!=null && !::MSU.isNull(s))
        {
            local f=::World.FactionManager.getFaction(this.m.Faction);
            if (f!=null && f.getBannerSmall()!="") return "ui/banners/"+f.getBannerSmall();
        }
        return "ui/banners/"+::World.Assets.getBanner()+"s";
    }
    function isValid(){ return this.m.IsValid && this.m.Flags.has("FH_Contract"); }
    function getSkulls(){ return this.m.Flags.getAsInt("FH_Skulls"); }
    function createStates()
    {
        this.m.States.push({ID="Running", function start(){}, function update(){}});
    }
    function createScreens()
    {
        this.m.Screens.push({
            ID="Detail", Title="", Text="", Image="", List=[], ShowEmployer=false, ShowDifficulty=true, ShowPayment=true,
            Options=[{Text="继续履约。",function getResult(){return 0;}}],
            function start()
            {
                local F=::PaleSovereign.FH, j=F.frontJob();
                this.Title=this.Contract.getName();
                if (j!=null) this.Text="[img]gfx/ui/events/pale/fh_"+F.FrontSpecs[j.Key].Art+".jpg[/img]"+F.frontText(j);
            }
        });
    }
    function buildText( text ){ return text; }
    function start()
    {
        this.m.IsStarted=true;
        this.setState("Running");
        this.setScreen("Detail");
    }
    function onPrepareVariables( vars ){}
    function cancel()
    {
        ::PaleSovereign.FH.closeFrontJob(this.m.Flags.get("FH_Contract"),"cancel",true);
    }
    function onCancel(){ this.cancel(); }
    function onCombatVictory( id ){}
    function onClear()
    {
        local F=::PaleSovereign.FH;
        if (F.Enabled && !F.Loading && !F.Creating && this.m.Flags.has("FH_Contract"))
            F.closeFrontJob(this.m.Flags.get("FH_Contract"),"expired",true);
    }
});
