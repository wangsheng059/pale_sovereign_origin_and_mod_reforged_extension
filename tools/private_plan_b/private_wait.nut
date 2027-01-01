// Appended to private_modes in the test or private mirror only.
F.privateBoundSidearm <- function(actor, cmd, item) {
    if (actor == null || ::MSU.isNull(actor) || item == null || ::MSU.isNull(item) || cmd == null
        || cmd.Kind != "qh_swap" || cmd.DestX != -8 || cmd.ActorID != actor.getID()
        || cmd.Round != ::Time.getRound() || !this.privateActive() || !this.privateControlled(actor)
        || cmd.SkillID != "bag:melee/" + item.getInstanceID()
        || !item.isItemType(::Const.Items.ItemType.Weapon)
        || item.isItemType(::Const.Items.ItemType.RangedWeapon) || item.isItemType(::Const.Items.ItemType.TwoHanded)) return false;
    local main = actor.getMainhandItem(), items = actor.getItems();
    local qh = actor.getSkills().getSkillByID("perk.quick_hands");
    if (main == null || !main.isItemType(::Const.Items.ItemType.RangedWeapon) || qh == null || qh.m.IsSpent) return false;
    local price = [main, item];
    foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        if (bi != null && bi != -1 && bi.getInstanceID() == item.getInstanceID())
            return items.getActionCost(price) == 0 && items.isActionAffordable(price);
    return false;
};

F.privateWaitCurrent <- function(actor, cmd) {
    if (actor == null || ::MSU.isNull(actor) || cmd == null || cmd.Kind != "wait"
        || cmd.ActorID != actor.getID() || cmd.Round != ::Time.getRound()
        || !this.privateActive() || !this.privateControlled(actor) || !actor.isPlacedOnMap()
        || actor.isWaitActionSpent() || !::Tactical.TurnSequenceBar.canEntityWait(actor)) return false;
    local current = ::Tactical.TurnSequenceBar.getActiveEntity();
    if (current == null || ::MSU.isNull(current) || current.getID() != actor.getID()) return false;
    // A follow-up was validated against the post-action AP, phase and tile
    // at promotion. The original request describes the previous position.
    if ("FromFollowUp" in cmd && cmd.FromFollowUp) return this.canMeaningfullyWait(actor);
    local key = ::Time.getRound() + ":" + actor.getID() + ":" + actor.getActionPoints() + ":" + actor.getTile().ID;
    local sig = this.planBStateSig(actor);
    return "StepKey" in cmd && (cmd.StepKey == "atomic:" + key + ":0:" + sig
        || cmd.StepKey == "retry1:" + key + ":" + sig) && this.canMeaningfullyWait(actor);
};

F.privateWaitArbitration <- function() {
    if ("WaitInstalled" in this.Private || !("PaleSovereign" in ::getroottable())
        || !("Mounts" in ::PaleSovereign) || !("AI" in ::PaleSovereign.Mounts)) return;
    local ai = ::PaleSovereign.Mounts.AI;
    if (!("resolvePick" in ai)) return;
    local resolve = ai.resolvePick;
    ai.resolvePick = function(agent, riding, saved) {
        local front = null, prior = 0.0;
        if (saved.Priority != "anti_forced_landing" && saved.Priority != "mentor_emergency"
            && F.Rollout.ServerOnline && (F.Private.LastMode == 1 || F.Private.LastMode == 2)) {
            local candidate = agent.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline);
            if (candidate != null && candidate.m.Score > 0.0 && candidate.m.Mode == "wait"
                && candidate.m.IsPlanBAtomic && F.privateWaitCurrent(this.unwrap(agent.getActor()), candidate.m.LastPlanBCmd)) {
                front = candidate;
                prior = candidate.m.Score;
            }
        }
        local changed = resolve.call(this,agent,riding,saved);
        // Preserve the validated score, never create a wait or clear a
        // competing emergency. The caller rebuilds the sorted list.
        if (front != null && front.m.Score <= 0.0 && front.m.IsPlanBAtomic && front.m.Mode == "wait") {
            front.m.Score = prior;
            return true;
        }
        return changed;
    };
    this.Private.WaitInstalled <- true;
};
