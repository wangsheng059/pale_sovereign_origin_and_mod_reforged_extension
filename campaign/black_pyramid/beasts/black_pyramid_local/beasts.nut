// A fresh spawn and a restored champion must produce the same skills and skin.
// The saved skin is intentionally separate from the player-controlled ghoul skin.
local BP = ::LocalBlackPyramid;

BP.attachSkills <- function( unit, specs, agent )
{
    local skills = unit.getSkills();
    foreach (id, script in specs)
        if (!skills.hasSkill(id)) skills.add(::new("scripts/skills/" + script));
    if (unit.m.AIAgent != null && unit.m.AIAgent.ClassName == agent) return;
    unit.m.AIAgent = ::new("scripts/ai/tactical/agents/" + agent);
    unit.m.AIAgent.setActor(unit);
};

BP.drawGhoul <- function( unit )
{
    local v = unit.m.BossVariant;
    unit.getSprite("body").setBrush("bust_ghoul_body_0" + v);
    unit.getSprite("head").setBrush("bust_ghoul_0" + v + "_head_01");
    local injury = unit.getSprite("injury");
    injury.setBrush("bust_ghoul_0" + v + "_injured");
    injury.Visible = false;
    injury.Alpha = 255;
    unit.setDirty(true);
};

BP.setupGhoul <- function( unit, restore = false )
{
    if (BP.isOwned(unit)) return;
    local flags = unit.getFlags();
    local variant = flags.has("LocalBP_GhoulVariant") ? flags.get("LocalBP_GhoulVariant") : 0;
    if (variant != 5 && variant != 6)
    {
        try { variant = unit.m.BossVariant; } catch (e) {}
        if (variant != 5 && variant != 6) variant = 5 + (::Math.abs(unit.getID()) % 2);
        flags.set("LocalBP_GhoulVariant", variant);
    }
    unit.m.BossVariant <- variant;
    flags.add("isChampionGhoul");
    BP.drawGhoul(unit);
    if (restore && unit.hasSprite("socket")) unit.getSprite("socket").setBrush("bust_miniboss_beast_x");
    unit.grow = function( _instant = false )
    {
        if (this.m.Size < 3) this.m.Size = 3;
        local body = this.getSprite("body");
        body.Saturation = ::Math.maxf(0.5, body.Saturation - 0.05);
        body.varyColor(0.02, 0.01, 0.0);
        this.setHitpoints(this.getHitpointsMax());
        BP.drawGhoul(this);
    };
    unit.onUpdateInjuryLayer = function() { BP.drawGhoul(this); };
    BP.attachSkills(unit, {
        "effects.ghoul_boss_phases": "effects/ghoul_boss_phases_skill",
        "actives.ghoul_boss_swallow": "actives/ghoul_boss_swallow_skill",
        "actives.ghoul_boss_devour_ally": "actives/ghoul_boss_devour_ally_skill"
    }, "ghoul_boss_agent");
};

BP.setupSpider <- function( unit, restore = false )
{
    if (BP.isOwned(unit)) return;
    unit.getFlags().add("isChampionSpider");
    foreach (id in ["body", "head", "legs_back", "legs_front"])
        unit.getSprite(id).setBrush("bust_spider_" + id + "_05");
    unit.getSprite("injury").setBrush("bust_spider_05_injured");
    if (restore)
    {
        if (unit.hasSprite("socket")) unit.getSprite("socket").setBrush("bust_miniboss_beast_x");
        unit.getSprite("injury").Visible = false;
        unit.setSize(1.0);
        local offset = unit.createVec(0, -8.0);
        foreach (id in ["body", "head", "injury", "legs_back", "legs_front"]) unit.setSpriteOffset(id, offset);
    }
    BP.attachSkills(unit, {
        "effects.spider_boss_phases": "effects/spider_boss_phases_skill",
        "actives.spider_boss_web_spawn": "actives/spider_boss_web_spawn_skill"
    }, "spider_boss_agent");
};

BP.setupSerpent <- function( unit )
{
    if (BP.isOwned(unit)) return;
    local hook = unit.getSkills().getSkillByID("actives.serpent_hook");
    if (hook != null) hook.removeSelf();
    if (unit.m.Variant >= 4) unit.getSprite("body").setBrush("bust_snake_0" + unit.m.Variant + "_head_01");
    BP.attachSkills(unit, {
        "actives.serpent_boss_spit": "actives/serpent_boss_spit_skill",
        "actives.serpent_boss_rotation": "actives/serpent_boss_rotation_skill"
    }, "serpent_boss_agent");
};
