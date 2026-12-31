local B = ::BBFusion, E = ::Elemental;
B.Bands <- {
    DMG = [[1,3],[3,6],[5,10],[8,14]], DmgLight = [[1,2],[2,3],[3,5],[5,7]], DmgHeavy = [[2,3],[3,5],[5,7],[7,10]],
    IGN = [[1,2],[1,3],[2,5],[3,8]], ARM = [[2,4],[2,6],[4,10],[6,16]],
    HEAD = [[2,8],[5,13],[8,18],[10,23]], FAT = [[1,1],[1,2],[1,3],[2,4]], DUR = [[2,7],[6,13],[9,18],[13,25]],
    ACC = [[1,4],[2,6],[3,8],[4,10]], AMMO = [[1,1],[2,2],[3,3],[4,5]], SHD = [[2,5],[4,8],[6,12],[9,14]],
    Plate = [[3,8],[5,14],[8,19],[12,26]], Shield = [[5,12],[10,20],[15,28],[22,38]],
    Defense = [[6,12],[10,18],[15,25],[22,34]], Flat = [[1,1],[1,2],[2,3],[3,4]],
    Light = [[1,2],[2,3],[3,5],[4,6]], Heavy = [[2,3],[3,5],[4,6],[6,9]],
    Resist = [[10,15],[15,20],[20,26],[25,35]], Body = [[11,16],[16,23],[23,30],[30,40]],
    Magic = [null,null,[2,3],[3,5]], BodyMagic = [null,null,[3,4],[4,6]], Physical = [null,null,null,[1,3]]
};
// Both historical presets use these same published probabilities.
B.PositiveChance <- {A_moderate=[70,80,85,90],B_aggressive=[70,80,85,90]};
B.isNamed <- function(it)
{
    if (it == null || ::MSU.isNull(it)) return false;
    local t = ::Const.Items.ItemType;
    try
    {
        if ("Named" in t && it.isItemType(t.Named)) return true;
        if ("Legendary" in t && it.isItemType(t.Legendary)) return true;
    } catch (e) {}
    return false;
};
B.qualityFloor <- function(shop, named = false)
{
    return named ? (shop ? 951 : 931) : 1;
};
B.quality <- function(shop, roll, named = false)
{
    local limits = shop ? [800,950,985,995] : [760,930,975,990];
    if (named && roll <= limits[1]) return 2;
    foreach (tier, limit in limits)
        if (roll <= limit) return tier;
    return 4;
};
B.slots <- function(kind, tier, roll)
{
    if (tier < 1) return 0;
    if (kind == "shield") return tier + (tier == 4 && roll > 65 ? 1 : 0);
    local weapon = kind == "weapon", odds = weapon ? [70,60,55,50] : [65,60,40,50];
    return (weapon ? tier : [1,2,2,3][tier-1]) + (roll > odds[tier-1] ? 1 : 0);
};
B.field <- function(it, k, fallback = 0)
{
    try { local v = it.m[k]; return v == null ? fallback : v; } catch (e) { return fallback; }
};
B.kind <- function(it)
{
    if (it == null || ::MSU.isNull(it)) return null;
    local t = ::Const.Items.ItemType;
    try
    {
        if (("Tool" in t && it.isItemType(t.Tool)) || ("ArmorUpgrade" in t && it.isItemType(t.ArmorUpgrade))) return null;
        if (it.isItemType(t.Weapon)) return "weapon";
        if (it.isItemType(t.Helmet)) return "helmet";
        if (it.isItemType(t.Shield)) return "shield";
        if (it.isItemType(t.Armor)) return "armor";
    } catch (e) {}
    return null;
};
B.IsEligible <- function(it)
{
    if (this.kind(it) == null) return false;
    local id = it.getID();
    if (id=="weapon.pale_staff" || this.field(it,"PaleReplica",false)) return false;
    if ("PaleSovereign" in ::getroottable())
    {
        local s=::PaleSovereign;
        if ("Mounts" in s && "isMountGear" in s.Mounts && s.Mounts.isMountGear(it)) return false;
        if ("FH" in s && "isCopy" in s.FH)
        {
            if (s.FH.isCopy(it)) return false;
            if (s.FH.MakingKit!=null && ::IO.scriptFilenameByHash(it.ClassNameHash)==s.FH.MakingKit) return false;
            if (this.field(it,"FH_GoblinFit",false) && "goblinsAllowed" in s.FH && !s.FH.goblinsAllowed(it)) return false;
        }
    }
    if (id == null || id.find("banner") != null || id.find("tool.") == 0 || id.find("armor_upgrade") != null
        || id.find("pale_mount") != null || id.find("pale_barding") != null || id.find("pale_bone_staff_01") != null) return false;
    foreach (mark in ["BBF_SkipBaseBake","IsTemporary","PaleTemporary","PaleCopy","PaleNoFusion","PaleMountArmor","PaleMountRecord"])
        if (this.field(it, mark, false)) return false;
    if (this.field(it, "PaleGoblinAdapted", false) && !this.field(it, "PaleGoblinForged", false)) return false;
    return true;
};
B.WithOutdoorRollContext <- function(make)
{
    ++this.OutdoorDepth;
    local value = null;
    try { value = make(); } catch (e) { --this.OutdoorDepth; throw e; }
    --this.OutdoorDepth;
    return value;
};
B.rollingPool <- function(it, rec, tier, used, elemCount)
{
    local cfg = this.Diablo.MSU, weapon = rec.Kind == "weapon", shield = rec.Kind == "shield", body = rec.Kind == "armor";
    local entries = [], normal = [], pool = [], ext = E.enabled();
    if (weapon)
    {
        normal = ["DMG","IGN","ARM","HEAD","FAT","ACC"];
        if (this.field(it, "AmmoMax") > 0 && it.isWeaponType(::Const.Items.WeaponType.Throwing)) normal.push("AMMO");
        if (this.field(it, "ShieldDamage") > 0) normal.push("SHD");
        if (it.isItemType(::Const.Items.ItemType.MeleeWeapon) && this.field(it, "Reach") > 0) normal.push("RNG");
    }
    else if (shield) normal = ["DUR","MDEF","RDEF","FAT","SHD"];
    local extra = ext && (weapon ? cfg.BBFusion_EnableElemWeaponAffix : cfg.BBFusion_EnableArmorResistAffix);
    local heavy = weapon && (it.isItemType(::Const.Items.ItemType.TwoHanded) || (it.isItemType(::Const.Items.ItemType.RangedWeapon) && !it.isWeaponType(::Const.Items.WeaponType.Throwing)));
    foreach (key in normal)
    {
        if (key in used) continue;
        local band = shield ? (key == "DUR" ? "Shield" : (key == "FAT" || key == "SHD" ? "Flat" : "Defense")) : (key == "DMG" ? (heavy ? "DmgHeavy" : "DmgLight") : key);
        entries.push({Key=key, Band=band, Positive=false});
    }
    if (entries.len() > 0) pool.push({Weight=weapon ? 72 : 65, Items=entries});
    if (!extra) return pool;
    local special = [];
    if (!weapon || elemCount < 2)
    {
        foreach (school in E.Schools)
        {
            local key = (weapon ? "ELEM_" : "RES_") + school.toupper();
            if (key in used) continue;
            special.push({Key=key, Band=weapon ? (heavy ? "Heavy" : "Light") : (body ? "Body" : "Resist"), Positive=true});
        }
    }
    if (special.len() > 0) pool.push({Weight=weapon ? 28 : (shield ? 35 : 80),Items=special});
    if (!weapon && tier >= 3 && !("RES_MAGIC" in used))
        pool.push({Weight=12,Items=[{Key="RES_MAGIC",Band=body ? "BodyMagic" : "Magic",Positive=true}]});
    if ((body || shield) && tier == 4 && rec.Original.StaminaModifier <= -15 && !("RES_PHYSICAL" in used))
        pool.push({Weight=8,Items=[{Key="RES_PHYSICAL",Band="Physical",Positive=true}]});
    return pool;
};
B.roll <- function(it, rec, tier, count)
{
    local stats = { Kind=rec.Kind, TierName=this.Categories[tier], TierID=tier, Keys=[] }, used = {}, elem = 0;
    local cfg = this.Diablo.MSU, positive = false;
    if (!tier) return stats;
    if (rec.Kind == "weapon" && "fixedChannels" in E)
        foreach (part in E.fixedChannels(it, null, false))
        {
            local key = "ELEM_" + part.School.toupper();
            if (!(key in used)) { used[key] <- true; ++elem; }
        }
    for (local i = 0; i < count; ++i)
    {
        local pick = null;
        if (i == 0 && (rec.Kind == "helmet" || rec.Kind == "armor"))
            { pick = {Key=rec.Kind == "helmet" ? "HEAD" : "ARM",Band="Plate",Positive=false}; }
        else
        {
            local total = 0, pool = this.rollingPool(it, rec, tier, used, elem);
            foreach (group in pool) total += group.Weight;
            if (!total) break;
            local n = ::Math.rand(1,total);
            foreach (group in pool)
            {
                n -= group.Weight;
                if (n <= 0) { pick = group.Items[::Math.rand(0,group.Items.len()-1)]; break; }
            }
        }
        local key = pick.Key, v = 0;
        if (key == "RNG") v = tier <= 2 ? 1 : (::Math.rand(1,100) <= (tier == 3 ? 75 : 35) ? 1 : 2);
        else
        {
            local span = this.Bands[pick.Band][tier-1];
            v = ::Math.rand(span[0], span[1]);
        }
        if (!pick.Positive && cfg.EnableBadStats && (key != "RNG" || tier == 1) && ::Math.rand(1,100) > this.PositiveChance[cfg.BadStatPreset][tier-1]) v = -v;
        if (v > 0) positive = true;
        stats[key] <- v;
        stats.Keys.push(key);
        used[key] <- true;
        if (key.find("ELEM_") == 0) ++elem;
    }
    if (!positive && cfg.GuaranteeOnePositive && stats.Keys.len() > 0) stats[stats.Keys[0]] *= -1;
    return stats;
};
