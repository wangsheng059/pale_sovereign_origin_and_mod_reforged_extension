local S = ::PaleSovereign, F = S.FH;

// Keep the canonical poison ID so antidotes, treatment and the wait guard agree.
S.giveSpiderPoison <- function( target, high )
{
    if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying() || this.isUndeadTarget(target)
        || target.getCurrentProperties().IsImmuneToPoison) return false;
    local skills = target.getSkills(), effect = skills.getSkillByID("effects.spider_poison");
    if (effect != null && effect.m.FH_Strong && !high) return false;
    local fresh = effect == null;
    if (fresh) effect = ::new("scripts/skills/effects/spider_poison_effect");
    if (high)
    {
        effect.m.FH_Strong = true;
        effect.m.Name = "高阶蛛毒";
        effect.m.Icon = "skills/pale_giant_spider_poison.png";
        effect.m.IconMini = "mini_pale_giant_spider_poison";
        effect.m.Overlay = "pale_giant_spider_poison";
        effect.setDamage(8);
    }
    if (fresh) skills.add(effect);
    else effect.resetTime();
    target.setDirty(true);
    return true;
};
S.Mod.hook("scripts/skills/effects/spider_poison_effect", function(q)
{
    q.m.FH_Strong <- false;
    q.onUpdate = @(__original) function( p )
    {
        __original(p);
        if (this.m.FH_Strong) p.Initiative -= 10;
    };
    q.getDescription = @(__original) function()
    {
        return __original() + (this.m.FH_Strong ? " 主动值 −10。普通蛛毒无法覆盖高阶蛛毒。" : "");
    };
});
F.makeUnique <- function( item )
{
    if (item == null || ::MSU.isNull(item)) return null;
    item.m.FH_Protected <- true;
    item.m.NoSoulInheritClone <- true;
    item.m.IsDroppedAsLoot = false;
    return item;
};
F.isCopy <- function( item )
{
    if (item == null || ::MSU.isNull(item)) return false;
    try { return item.m.FH_Protected == true; } catch (e) { return false; }
};
F.legend <- function( key )
{
    return ::new("scripts/items/weapons/legendary/pale_fh_" + key);
};
F.MakingKit <- null;
F.give <- function( a, path, bag = false, locked = true )
{
    if (path == null || path == "") return null;
    local prev = this.MakingKit, item = null, failure = null;
    if (locked) this.MakingKit = "scripts/items/" + path;
    try { item = ::new("scripts/items/" + path); }
    catch (e) { failure = e; }
    this.MakingKit = prev;
    if (failure != null) throw failure;
    if (locked) this.makeUnique(item);
    if (bag) a.getItems().addToBag(item);
    else a.getItems().equip(item);
    return item;
};
F.giveSkill <- function( a, path )
{
    local s = ::new("scripts/skills/" + path);
    if (!a.getSkills().hasSkill(s.getID())) a.getSkills().add(s);
};
F.applyStats <- function( a, stats )
{
    local b = a.getBaseProperties();
    foreach (i,key in ["Hitpoints","Stamina","Bravery","Initiative","MeleeSkill","RangedSkill","MeleeDefense","RangedDefense","ActionPoints"])
        b[key] = stats[i];
    a.m.CurrentProperties = clone b;
    a.setHitpoints(stats[0]);
    a.setActionPoints(stats[8]);
};
F.spiderStats <- function( a )
{
    this.applyStats(a,[310,140,85,128,76,0,16,14,9]);
    local b = a.getBaseProperties();
    b.Reach = 7;
    b.Armor[::Const.BodyPart.Head] = 110;
    b.Armor[::Const.BodyPart.Body] = 135;
    b.ArmorMax[::Const.BodyPart.Head] = 110;
    b.ArmorMax[::Const.BodyPart.Body] = 135;
    b.IsImmuneToRoot = false;
    a.m.CurrentProperties = clone b;
    local t = ::Const.Tactical.TerrainType;
    a.m.ActionPointCosts = clone ::Const.DefaultMovementAPCost;
    a.m.FatigueCosts = clone ::Const.DefaultMovementFatigueCost;
    foreach (i in [t.Forest,t.Swamp,t.RoughGround])
    {
        a.m.ActionPointCosts[i] = ::Math.max(1, a.m.ActionPointCosts[i]/2);
        a.m.FatigueCosts[i] = ::Math.max(1, a.m.FatigueCosts[i]/2);
    }
    a.m.LevelFatigueCost = ::Math.max(1,a.m.LevelFatigueCost/2);
    a.getFlags().set("FH_Special", true);
    a.getFlags().set("PaleBodyMass",S.Mounts.sizeMass(7));
};
