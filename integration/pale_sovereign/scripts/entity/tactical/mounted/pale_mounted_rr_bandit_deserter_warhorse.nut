// Mounted enemy candidate subclass: rr_bandit_deserter (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_bandit_deserter_warhorse <- ::inherit("scripts/entity/tactical/enemies/rr_bandit_deserter", {
    m = {
        PaleMountCandidateUnit = "rr_bandit_deserter",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.rr_bandit_deserter.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_bandit_deserter", "warhorse");
    }
});
