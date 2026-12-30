// Legacy types and the existing flyer roster must be registered before these append-only entries.
local A=::AC_PH_Compat,N=::BGP.NecroPet,C=::Const.Companions,S=::PaleSovereign,F=S.FH,M=S.Mounts;
if (!F.Ready || !("FrontierSpecies" in F)) return;
A.registerFlightPets95Plus();
// Register living frontier/flight pets only into the decoupled living anatomy table (never undead pools).
if (!("LivingAnatomy" in A)) A.LivingAnatomy <- {};
foreach (k,groupName in {WildWyvern="winged",WildWyvernYoung="winged",WildGryphon="winged",
    WildEagle="winged",FrostEagle="winged",BPAshVulture="winged",WildGiantSpider="spider"})
    if (k in C.TypeList) A.LivingAnatomy[C.TypeList[k]] <- groupName;
local slots=["wild_tundra_mammoth","barbarian_tundra_mammoth","wild_rock_unhold","orc_rock_unhold","orc_bog_unhold",
    "orc_scar_snatcher","orc_bone_flayer","orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter"];
local nameOf=function(name) {return function(){return name;};};
local iconOf=function(path) {return function(v){return path;};};
local unit=function(key,dead)
{
    local profile=F.FrontierSpecies[key], type=dead?"BGP_"+key:profile[0], stats=profile[7];
    if (type in C.TypeList) return;
    local id=C.Library.len(), mammoth=key.find("mammoth")!=null, creature=mammoth || key.find("unhold")!=null;
    local label=(dead?"亡灵":"驯服的")+profile[1], image=F.Racials[profile[11]][2], icon="skills/fh_"+image;
    local shell=dead?"scripts/entity/tactical/bgp_pet/bgp_pet_"+key:"scripts/companions/types/companions_pale_"+key;
    local tooltip=dead?"放出受缚亡灵。战斗结束回到棺椁。":"放出驯服的战兽，战斗结束可重新收回。";
    if (mammoth) tooltip+="可上鞍为三阶"+(dead?"骸骨猛犸":"冻原猛犸")+"。等级与冠军血统不改变阶位。";
    local art=dead?"tools/bgp_necro_vessel_70x70.png":"pale/pet_"+key+".png";
    local release=dead?"tools/bgp_necro_vessel_empty_70x70.png":"tools/hound_01_leash_70x70.png";
    local group=creature?"beast":"orc", snd=dead?"sounds/enemies/necromancer_01.wav":"sounds/combat/armor_leather_impact_03.wav";
    local def={ID="accessory."+(dead?"bgp_pet_":"pale_pet_")+key,Type=id,Name=nameOf(label),NameUnleashed=dead?"棺椁":"战兽束索",
        Description=tooltip,DescriptionUnleashed=label+"已经放出。",IconLeashed=iconOf(art),IconUnleashed=release,Value=dead?1500:2200,
        PartyStrength=profile[3],MaxPerCompany=dead?N.MaxPerCompany:2,Variant=function(){return 1;},BasicQuirks=[],
        BasicAttributes={Hitpoints=stats[0],Stamina=stats[1],Bravery=stats[2],Initiative=stats[3],MeleeSkill=stats[4],RangedSkill=stats[5],
            MeleeDefense=stats[6],RangedDefense=stats[7]},PreferredAttribute=::Const.Attributes.MeleeSkill,Script=shell,ArmorScript=null,
        UnleashSounds=[snd],InventorySounds=["sounds/combat/armor_leather_impact_03.wav"],
        Unleash={Script="scripts/companions/onequip/companions_unleash",Icon=iconOf(icon+".png"),IconDisabled=iconOf(icon+"_sw.png"),Overlay="",onActorDied=true},
        Leash={Script="scripts/companions/onequip/companions_leash",Icon=iconOf(icon+".png"),IconDisabled=iconOf(icon+"_sw.png"),Overlay=""}};
    C.TypeList[type] <- id;
    C.Library.push(def);
    if (dead)
    {
        N.addDef(key,label,group,::Const.Attributes.MeleeSkill);
        local d=N.Defs.top();
        N.TypeDefs[id] <- d;N.Types[d.Wrapper] <- id;N.OwnTypes[id] <- true;
        M.Coffins.PrototypeRules[key] <- {Role=mammoth?"mount":creature?"foot":key=="orc_feral_boar_reaver"?"rider":"foot",
            Group=key=="orc_feral_boar_reaver"?"orc_boar":"",Category=group,Reason=creature?"大型战兽不再额外配骑。":"沿用该战士原有作战方式。"};
    }
    else
    {
        if (A.RestrainedBeastKeys.find(type)==null) A.RestrainedBeastKeys.push(type);
        A.LivingAnatomy[id] <- mammoth ? "quadruped" : "biped";
    }
    if (mammoth)
    {
        local mount=dead?"undead_mammoth":"tundra_mammoth";
        M.Pets.SaddleRules[type] <- {Base=mount,Upgraded=mount,Undead=dead,Label=label};
    }
};
foreach (index,key in slots) if (index<5) unit(key,false);
foreach (key in slots) unit(key,true);
local previous=C.resolveTameType;
C.resolveTameType=function(e,tamer=null)
{
    if (e==null || ::MSU.isNull(e) || ::AC.Claims.protectedTarget(e)) return null;
    if (e.isAlive() && !e.getFlags().has("undead") && !e.getFlags().has("bgp_necro_minion"))
    {
        foreach (i,k in slots) if (e.ClassName==k)
        {
            if (i>=5 || !F.on(i<2?"BarbarianHub":"OrcHub")) return null;
            return C.TypeList[F.FrontierSpecies[k][0]];
        }
    }
    return previous.call(this,e,tamer);
};
