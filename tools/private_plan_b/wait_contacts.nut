    // Test-only observation. Do not pass hidden IDs, tiles or stats to either planner.
    local strictContacts = "mayTrackCurrentOpponent" in AI;
    local profileCalls = 0, profileHidden = 0, profileSlots = 0, deniedContacts = 0;
    local priorProfile = AI.collectKnownEnemies;
    AI.collectKnownEnemies = function(behavior,actor,visible) {
        local result = priorProfile.call(this,behavior,actor,visible);
        if (!bench.Active || !this.isPlayerAlliedFaction(actor)) return result;
        ++profileCalls;
        profileSlots += result.len();
        local hidden = 0;
        foreach (foe in result)
            if (foe.isHiddenToPlayer() || !foe.getTile().IsVisibleForPlayer) ++hidden;
        if (hidden != 0) {
            profileHidden += hidden;
            ::logInfo("[PrivatePB] nonPublicProfile " + ::Time.getRound() + " " + actor.getID()
                + " " + actor.getActionPoints() + " " + hidden);
        }
        return result;
    };
    if (strictContacts) {
        local priorSight = AI.mayTrackCurrentOpponent;
        AI.mayTrackCurrentOpponent = function(actor,foe) {
            local ok = priorSight.call(this,actor,foe);
            if (bench.Active && !ok) ++deniedContacts;
            return ok;
        };
    }
    mod.hook("scripts/ai/tactical/behaviors/ai_pale_mounted_charge",function(q) {
        q.onExecute = @(__original) function(_entity) {
            if (bench.Active && this.m.Mode == "wait" && AI.isEntityValid(_entity) && AI.isPlayerAlliedFaction(_entity))
                ::logInfo("[PrivatePB] mountedWait " + ::Time.getRound() + " " + _entity.getID()
                    + " " + _entity.getActionPoints() + " " + this.m.SkillID);
            if (bench.Active && this.m.Mode == "move_only" && this.m.SkillID == "move_net_cover"
                && AI.isEntityValid(_entity) && AI.isPlayerAlliedFaction(_entity) && this.m.StepTile != null)
                ::logInfo("[PrivatePB] netCover " + ::Time.getRound() + " " + _entity.getID() + " "
                    + _entity.getActionPoints() + " " + _entity.getTile().ID + " " + this.m.StepTile.ID);
            return __original(_entity);
        };
    });
    local function finishContacts(c) {
        ::logInfo("[PrivatePB] profiles " + strictContacts + " " + profileCalls + " "
            + profileSlots + " " + profileHidden + " " + deniedContacts);
        if (strictContacts) c.eq(profileHidden,0,"player profiles contain only public opponents");
        profileCalls = 0;
        profileSlots = 0;
        profileHidden = 0;
        deniedContacts = 0;
    }
