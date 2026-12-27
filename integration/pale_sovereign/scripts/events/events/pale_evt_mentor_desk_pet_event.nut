// P5 World-Map Random Event (event.pale_evt_mentor_desk_pet, Section 5.4).
this.pale_evt_mentor_desk_pet_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_desk_pet";
        this.m.Title = "案头打盹的异兽";
        this.m.Cooldown = 28.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_desk_pet.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (true)
        {
            _options.push({
                Text = "任它在靴边烤火安睡，指尖在它额前点下一道护魂微印。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro2 != null) _event.addXP(_event.m.Bro2, 180);
                    else if (_event.chief() != null) _event.addXP(_event.chief(), 180);
                    _event.addMoodAllLiving(1.0, "见主帅容许营中异兽在主帐炭盆旁打盹");
                    _event.m.Message = "你用干布不紧不慢地拭去羊皮卷上的墨迹，指尖凝起一点微凉魂印按入%petname%眉心，又朝帐外呆立的%bro2%摆了摆手。主帅大帐竟容得下一只闯祸异兽酣睡的消息传开后，活人弟兄神色都松快了不少。";
                    return "B";
                }
            });
        }
        if (_event.chief() != null)
        {
            _options.push({
                Text = "趁它贴近魂灯熟睡，仔细记录异兽血脉对魂火的脉搏反应。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.chief(), 210);
                    _event.addAsset("medicine", 8);
                    _event.m.Message = "你换过一张新纸，以指背搭住%petname%颈侧跳动的血管，详尽记下凡兽与死灵灯火近距离共处时的呼吸节律，顺手调配出几包安神止血的实用药散。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "冷叱一声将它惊醒，命%bro2%立刻拎回笼舍锁好。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addStat(_event.chief(), "Bravery", 1);
                    _event.m.Message = "你曲指在木案上重重一叩，%petname%激灵灵惊醒，夹着尾巴钻回%bro2%怀里。主帐重归冷寂，案上的阵图容不得半点杂乱打搅。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "深夜营帐外的巡逻脚步早已远去，你独自伏在行军木案前，借着魂灯幽青的火苗推演魂炉缚骨阵图的边角纹路。帐帘底下忽然钻进一阵极轻的窸窣声——队里豢养的那只【%petname%】不知何时挣脱了笼舍松脱的木插销，熟门熟路地摸进主帅大帐，一屁股蜷在炭盆与魂灯交界的暖处打起了盹。\n\n它睡梦里舒展爪翼翻了个身，尾巴啪地扫翻了案角半满的骨粉墨瓶。漆黑墨汁顺着羊皮卷边缘蜿蜒流淌，这小畜生却毫无悔意地把脑袋搁在你的靴尖上呼呼低鸣；帐外奉命寻宠找过来的%bro2%掀开半角门帘，瞧见满案狼藉顿时吓得脸色发白，僵在原地大气也不敢出，生怕你一怒之下把这闯祸精连皮带骨扔进魂炉。炭盆里的松柴噼啪轻响了一声，映着案头尚未干透的墨痕。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local pets = this.collectOwnedPets();
            if (pets.len() == 0) return;
            this.m.Score = 10;
        }
        catch (e)
        {
            this.m.Score = 0;
        }
    }

    function onPrepare()
    {
        this.m.Effects = [];
        this.m.Message = "";
            this.m.Bro1 = this.chief();
            local pets = this.collectOwnedPets();
            this.m.PetEntry = pets.len() > 0 ? ::MSU.Array.rand(pets) : null;
            local liv = this.livingBros();
            this.m.Bro2 = (this.m.PetEntry != null && this.m.PetEntry.Holder != null && this.m.PetEntry.Holder.getID() != this.m.Bro1.getID())
                ? this.m.PetEntry.Holder
                : (liv.len() > 0 ? ::MSU.Array.rand(liv) : null);
    }
});
