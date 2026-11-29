
    local function moraleStateKey(a) {
        return ::Time.getRound() + "-" + a.getID() + "-" + a.getTile().ID + "-" + a.getActionPoints();
    }
    local function moraleStats() {
        local st = M.CurStat;
        if (!("MoraleProbe" in st)) st.MoraleProbe <- { States = {}, Counts = [0,0,0,0,0],
            Selected = [0,0,0,0,0], Attacked = {}, Higher = 0, Other = 0 };
        return st.MoraleProbe;
    }
    ::BGP.Autopilot.Frontline.observeAdjacentMorale <- function(a, t, sk, chain, mult) {
        if (!M.CombatActive || !M.MirrorReady || M.CurStat == null) return;
        local p = moraleStats();
        local key = moraleStateKey(a);
        if (!(key in p.States)) p.States[key] <- {};
        local byTarget = p.States[key];
        local id = t.getID() + "/" + sk.getID();
        local fleeing = t.getMoraleState() == ::Const.MoraleState.Fleeing;
        local idx = chain ? (fleeing ? 2 : 3) : (fleeing ? 0 : (mult < 1.0 ? 1 : 4));
        if (!(id in byTarget)) {
            byTarget[id] <- { Idx = idx, Morale = t.getMoraleState() };
            ++p.Counts[idx];
        }
    };
    mod.hook("scripts/skills/skill", function(q) {
        q.use = @(__original) function(_tile, _forFree = false) {
            if (!M.CombatActive || !M.MirrorReady || M.CurStat == null || _tile == null
                || !this.isAttack() || this.isRanged() || !_tile.IsOccupiedByActor || _forFree)
                return __original(_tile, _forFree);
            local container = this.getContainer();
            if (container == null || ::MSU.isNull(container)) return __original(_tile, _forFree);
            local a = container.getActor();
            if (::MSU.isNull(a) || !a.isPlacedOnMap() || a.getFaction() != ::Const.Faction.Player)
                return __original(_tile, _forFree);
            local p = moraleStats(), key = moraleStateKey(a);
            if (!(key in p.States) || key in p.Attacked) return __original(_tile, _forFree);
            local t = _tile.getEntity(), byTarget = p.States[key];
            local id = t.getID() + "/" + this.getID(), m = t.getMoraleState();
            local ap = a.getActionPoints(), higher = false;
            if (a.getTile().getDistanceTo(_tile) <= 1) {
                foreach (weak in byTarget) if (m > weak.Morale) { higher = true; break; }
            }
            local acted = __original(_tile, _forFree);
            if (acted || (!::MSU.isNull(a) && a.getActionPoints() < ap)) {
                if (id in byTarget) ++p.Selected[byTarget[id].Idx];
                else if (higher) ++p.Higher;
                else ++p.Other;
                p.Attacked[key] <- true;
            }
            return acted;
        };
    });
    local function reportMorale() {
        local p = moraleStats();
        local counts = "", chosen = "";
        foreach (i, n in p.Counts) {
            counts += (i ? "," : "") + n;
            chosen += (i ? "," : "") + p.Selected[i];
        }
        logM("P2SUM seed=" + M.ActiveSeed + " states=" + p.States.len() + " eval=" + counts
            + " chosen=" + chosen + " higher=" + p.Higher + " other=" + p.Other);
    }
