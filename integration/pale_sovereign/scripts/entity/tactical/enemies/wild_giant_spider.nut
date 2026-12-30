this.wild_giant_spider <- ::inherit("scripts/entity/tactical/actor", {
    m = { PaleFlyerVariant = 0, FH_Brush = "", FH_Dead = false },
    function create()
    {
        this.m.Type = ::Const.EntityType.WildGiantSpider;
        this.m.BloodType = ::Const.BloodType.Green;
        this.m.XP = ::Elemental.enabled() ? ::Const.Tactical.Actor.WildGiantSpider.XP : 420;
        this.m.BloodSplatterOffset = ::createVec(0,0);
        this.m.DecapitateSplatterOffset = ::createVec(-15,-15);
        this.actor.create();
        this.m.Name = "暗洞巨蛛";
        this.m.PaleFlyerVariant = ::Math.rand(0,3);
        this.m.Sound[::Const.Sound.ActorEvent.DamageReceived] = ["sounds/enemies/dlc2/giant_spider_hurt_01.wav","sounds/enemies/dlc2/giant_spider_hurt_03.wav"];
        this.m.Sound[::Const.Sound.ActorEvent.Death] = ["sounds/enemies/dlc2/giant_spider_death_01.wav","sounds/enemies/dlc2/giant_spider_death_03.wav"];
        this.getFlags().add("spider");
        this.getFlags().add("wild_giant_spider");
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/spider_agent");
        this.m.AIAgent.setActor(this);
    }
    function getFlyerVariant() { return this.m.PaleFlyerVariant; }
    function applyFlyerVariant( v )
    {
        v = ::Math.min(3,::Math.max(0,v.tointeger()));
        this.m.PaleFlyerVariant = v;
        this.getFlags().set("pale_flyer_variant",v);
        this.m.FH_Brush = (this.m.FH_Dead || this.getFlags().has("undead") ? "bust_fh_undead_spider_v" : "bust_fh_giant_spider_v") + v;
        if (!this.hasSprite("body")) return;
        local id = this.m.FH_Brush;
        if (!::doesBrushExist(id)) return;
        this.m.Items.getAppearance().Body = id;
        this.getSprite("body").setBrush(id);
        this.getSprite("injury").setBrush(id + "_injured");
        this.syncSpiderFacing();
    }
    // Both living and skeletal spiders use right-native art, unlike standalone flyers.
    function syncSpiderFacing()
    {
        local flip = !this.isAlliedWithPlayer();
        foreach (key in ["body","injury","body_blood"])
            if (this.hasSprite(key)) this.getSprite(key).setHorizontalFlipping(flip);
    }
    function onFactionChanged()
    {
        this.actor.onFactionChanged();
        this.syncSpiderFacing();
    }
    function onUpdateInjuryLayer()
    {
        this.actor.onUpdateInjuryLayer();
        this.syncSpiderFacing();
    }
    function onInit()
    {
        this.actor.onInit();
        local b = this.m.BaseProperties;
        b.FatigueEffectMult = 1.0;
        b.MoraleEffectMult = 1.0;
        b.IsImmuneToDisarm = true;
        b.FatigueRecoveryRate = 20;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;
        this.addSprite("socket").setBrush("bust_base_beasts");
        this.addSprite("body");
        this.addSprite("injury").Visible = false;
        this.addSprite("body_blood").Visible = false;
        this.addDefaultStatusSprites();
        ::PaleSovereign.FH.spiderStats(this);
        this.applyFlyerVariant(this.m.PaleFlyerVariant);
        foreach (path in ["actives/pale_giant_spider_bite","actives/pale_giant_spider_web","racial/pale_giant_spider","perks/perk_backstabber","perks/perk_fast_adaption"])
            ::PaleSovereign.FH.giveSkill(this,path);
        ::PaleSovereign.FH.addBehavior(this);
        ::PaleSovereign.applySpecies(this,"",["crippling_strikes", "overwhelm", "dodge", "hold_out", "rf_through_the_gaps"]);
        this.m.Skills.update();
    }
    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss()) return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");
        this.getFlags().set("PaleWasChampion",true);
        ::PaleSovereign.applySpecies(this,"",["nimble","head_hunter"]);
        this.m.Skills.update();
        return true;
    }
    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        if (_tile != null && this.getFlags().get("FH_Summoned") != true)
        {
            if (::doesBrushExist(this.m.FH_Brush + "_dead"))
                _tile.spawnDetail(this.m.FH_Brush + "_dead", ::Const.Tactical.DetailFlag.Corpse, ::Math.rand(0,1) == 1);
            this.spawnTerrainDropdownEffect(_tile);
            local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
            corpse.PaleFlyerVariant <- this.m.PaleFlyerVariant;
            corpse.PaleWasChampion <- this.getSkills().hasSkill("racial.champion") || this.getFlags().get("PaleWasChampion") == true;
            _tile.Properties.set("Corpse",corpse);
            ::Tactical.Entities.addCorpse(_tile);
            if (!this.m.FH_Dead && !this.getFlags().has("undead") && !this.isPlayerControlled() && this.getFaction() != ::Const.Faction.PlayerAnimals && this.getFlags().get("FH_NoLoot") != true)
            {
                for (local i=0;i<2;++i) ::new("scripts/items/misc/spider_silk_item").drop(_tile);
                if (::Math.rand(1,100) <= 45) ::new("scripts/items/misc/poison_gland_item").drop(_tile);
            }
        }
        this.getItems().dropAll(_tile,_killer,false);
        this.actor.onDeath(_killer,_skill,_tile,_fatalityType);
    }
});
