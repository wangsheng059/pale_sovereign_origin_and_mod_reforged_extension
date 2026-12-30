// Keep the public identity and the small set of paths other modules actually consume.
::NorthMod <- {
    ID="mod_north_expansion", Name="北地部族", Version="2.0.0", Screens={}, Circle=null,
    Fixes={
        DuelBro=null, DuelPending=false, RetirePending=false, PendingStoneHeroesReward=false,
        function resetStoneHeroesVisit()
        {
            local site=::NorthMod.stone();
            if (site!=null && ::World.Flags.get("NEM_StoneHeroesCleared")!=true) site.m.IsVisited=false;
        }
    }
};
local N=::NorthMod;
N.HooksMod <- ::Hooks.register(N.ID,N.Version,N.Name);
N.HooksMod.require("mod_msu");
N.HooksMod.queue([">mod_msu",">mod_reforged"],function()
{
    N.Mod <- ::MSU.Class.Mod(N.ID,N.Version,N.Name);
    local page=N.Mod.ModSettings.addPage("北地部族");
    page.addRangeSetting("StartingCamps",1,1,8,1,"开局发现的北地营地数");
    page.addBooleanSetting("RevealAllCamps",false,"劫掠者开局揭示全部北地营地");
    page.addRangeSetting("ThrallPenaltyPercent",100,0,100,5,"奴仆穿甲惩罚比例");
    page.addBooleanSetting("PredefinedBros",false,"剧情同伴使用预设天赋");
    foreach (file in ["const","utils","heraldry_hook","fathers_weapon_upgrades","duels"])
        ::include("pale_sovereign/north_expansion/"+file);
    ::Hooks.registerJS("ui/mods/nem_screens/duel_circle_screen.js");
    ::Hooks.registerCSS("ui/mods/nem_screens/nem_main.css");
    N.Screens.DuelCircleScreen <- ::new("scripts/ui/nem_screens/duel_circle_screen");
    ::MSU.UI.registerConnection(N.Screens.DuelCircleScreen);
    foreach (path in ["armor/special/heraldic_armor","shields/faction_heater_shield","shields/faction_kite_shield","shields/faction_wooden_shield"])
    {
        local field=path=="shields/faction_wooden_shield"?"Variant":"Faction";
        N.HooksMod.hook("scripts/items/"+path,function(q)
        {
            q.updateVariant = @(__original) function()
            {
                this.m[field]=N.Heraldry.normalizeBanner(this.m[field]);
                return __original();
            }
        });
    }
    N.HooksMod.hook("scripts/entity/tactical/human",function(q)
    {
        q.onDeath = @(__original) function(_killer,_skill,_tile,_fatalityType)
        {
            if (this.m.Surcoat!=null && N.Heraldry.isInvalidBanner(this.m.Surcoat)) this.m.Surcoat=null;
            return __original(_killer,_skill,_tile,_fatalityType);
        }
    });
    foreach (kind in ["sword","axe","blade","hammer","mace"])
    N.HooksMod.hook("scripts/items/weapons/named/fathers_"+kind,function(q)
    {
        q.onEquip = @(__original) function()
        {
            N.FathersWeapons.apply(this);
            return __original();
        }
        q.onDeserialize = @(__original) function(_in)
        {
            local r=__original(_in);
            N.FathersWeapons.apply(this);
            return r;
        }
    });
    N.HooksMod.hook("scripts/factions/barbarian_faction",function(q)
    {
        q.m.FH_LastSyncKey <- "";
        q.onUpdate = @(__original) function()
        {
            local ret=__original(), S=::PaleSovereign;
            if ("FH" in S && S.FH.on("BarbarianHub") && !S.FH.IsPreSim && !S.FH.Loading && S.FH.D.Stages[1] && "Front" in S.FH.D)
            {
                local z=S.FH.D.Front;
                local key=S.FH.D.Day+"."+z.NorthRelation+"."+z.War+"."+("BloodPact" in z && z.BloodPact)+"."+this.m.Units.len()+"."+this.m.Settlements.len();
                if (this.m.FH_LastSyncKey!=key)
                {
                    this.m.FH_LastSyncKey=key;
                    S.FH.syncNorth();
                }
            }
            return ret;
        }
    });
});
