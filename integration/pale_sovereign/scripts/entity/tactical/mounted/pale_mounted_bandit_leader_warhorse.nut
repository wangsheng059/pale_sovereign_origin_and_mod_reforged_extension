// Mounted enemy candidate subclass: bandit_leader (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_bandit_leader_warhorse <- ::inherit("scripts/entity/tactical/enemies/bandit_leader", {
    m = {
        PaleMountCandidateUnit = "bandit_leader",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.bandit_leader.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "bandit_leader", "warhorse");
    }
});
