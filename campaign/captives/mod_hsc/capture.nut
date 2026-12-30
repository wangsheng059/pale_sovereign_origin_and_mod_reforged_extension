// Resolve eligibility once, before the victim loses its effects or faction.
local H = ::HumanSlaveCapture, A = ::AC.Claims;

H.isCapturable <- function(victim, killer)
{
    if (A.Settled || this.Pending.len() >= this.Config.MaxCapturesPerBattle) return false;
    if (victim == null || killer == null || ::MSU.isNull(victim) || ::MSU.isNull(killer)) return false;
    if (!A.canStart(victim.getID()) || !::isKindOf(victim, "human")) return false;
    local side = killer.getFaction();
    if (side != ::Const.Faction.Player && side != ::Const.Faction.PlayerAnimals) return false;
    if (victim.getFaction() == ::Const.Faction.Player || victim.getFaction() == ::Const.Faction.PlayerAnimals
        || victim.isAlliedWith(killer) || A.protectedTarget(victim)) return false;
    local flags = victim.getFlags();
    if (flags.has("undead") || flags.has("PaleRaised") || flags.has("PaleAutoResurrected")
        || flags.has("PalePermanentUndead") || flags.has("PaleSoulbound")) return false;
    try { if (victim.getCurrentProperties().IsUndead) return false; } catch (noUndeadProperty) {}
    local ft = ::Const.FactionType;
    try
    {
        local kind = ::Const.EntityType.getDefaultFaction(victim.getType());
        if ([ft.Undead, ft.Orcs, ft.Goblins, ft.Beasts].find(kind) != null) return false;
    }
    catch (missingDefinition) {}
    if (this.Trial.Active || (this.EventCombat.Active && this.EventCombat.NoCapture)) return false;
    local battle = ::Tactical.State.getStrategicProperties();
    if (battle != null && (battle.IsArenaMode || battle.IsLootingProhibited)) return false;
    return !this.isCaptureSuspended();
};

H.victimName <- function(victim)
{
    local name = "";
    try { name = victim.getBackground().getName(); } catch (noBackground) {}
    if (name == null || name == "") name = victim.getName();
    if (name == null || name == "") name = ::Const.Strings.EntityName[victim.getType()];
    return name == null || name == "" ? this.L("敌人", "Enemy") : name;
};

H.captureChance <- function(netted)
{
    local key = netted ? "NetCaptureChance" : "CaptureChance";
    local value = this.getCfg(key, this.Config[key]);
    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive() && "manhunterCaptureBonus" in ::PaleSovereign)
        value += ::PaleSovereign.manhunterCaptureBonus();
    return ::Math.min(100, ::Math.max(0, value));
};

H.onActorDeath <- function(victim, killer)
{
    if (!this.isCapturable(victim, killer)) return false;
    local id = victim.getID();
    local netted = this.safeHasSkill(victim, "effects.net");
    if (::Math.rand(1,100) > this.captureChance(netted))
    {
        A.Rows[id] <- { State = "missed" };
        return false;
    }
    local entry = {
        Background = this.resolveBackground(victim), ClassName = victim.ClassName,
        Champion = this.Config.KeepChampion && (this.safeHasSkill(victim, "racial.champion") || victim.m.IsMiniboss),
        Brushes = this.Config.CopyAppearance ? this.captureAppearance(victim) : null,
        Netted = netted, BackgroundName = this.victimName(victim)
    };
    if ("HSC_BgExt" in ::getroottable() && ::HSC_BgExt.isPaleCrusaderActor(victim))
    {
        entry.PaleCrusader <- true;
        if (typeof entry.Brushes != "table") entry.Brushes = {};
        entry.Brushes["_pale_crusader"] <- "1";
    }
    if (netted)
    {
        if (typeof entry.Brushes != "table") entry.Brushes = {};
        entry.Brushes["_net"] <- "1";
    }
    this.captureOrigin(victim,entry);
    if (!A.reserve(id, entry)) return false;
    local name = ::Const.UI.getColorizedEntityName(victim);
    ::Tactical.EventLog.log(this.L(name + (netted ? "被困在网中" : "已被制服") + "。若未使用遗骸，胜利后可带回俘虏。",
        name + " can be taken prisoner after victory unless the remains are used."));
    return true;
};

// Clear transient in-memory combat flags when starting a new campaign or loading a save,
// preventing mid-trial / mid-event-combat S/L from permanently disabling capture.
H.resetRuntimeCombatState <- function()
{
    if (this.Trial != null)
    {
        this.Trial.Active = false;
        this.Trial.Participants = [];
        this.Trial.Items = [];
        this.Trial.LastWinner = null;
        this.Trial.ChampionData = {};
        this.Trial.EnemyDefs = [];
        this.Trial.Spawned = 0;
        this.Trial.Padded = false;
        this.Trial.PadAttempts = 0;
        this.Trial.ItemsRemoved = false;
        if ("FrontPaid" in this.Trial) this.Trial.FrontPaid = false;
        if ("FrontKills" in this.Trial) this.Trial.FrontKills = 0;
    }
    if (this.EventCombat != null)
    {
        this.EventCombat.Armed = false;
        this.EventCombat.Active = false;
        this.EventCombat.NoCapture = false;
        this.EventCombat.CombatID = "";
        this.EventCombat.Fought = [];
        this.EventCombat.TargetBro = null;
    }
    this.CaptureSuspendedUntil = 0;
    try { ::AC.Claims.reset(); } catch (e) {}
};

::mods_hookExactClass("states/world_state", function(o)
{
    local oldStart = o.startNewCampaign;
    o.startNewCampaign = function(...)
    {
        ::HumanSlaveCapture.resetRuntimeCombatState();
        local args = [this];
        args.extend(vargv);
        return oldStart.acall(args);
    };

    local oldDeser = o.onDeserialize;
    o.onDeserialize = function(...)
    {
        ::HumanSlaveCapture.resetRuntimeCombatState();
        local args = [this];
        args.extend(vargv);
        return oldDeser.acall(args);
    };
});
