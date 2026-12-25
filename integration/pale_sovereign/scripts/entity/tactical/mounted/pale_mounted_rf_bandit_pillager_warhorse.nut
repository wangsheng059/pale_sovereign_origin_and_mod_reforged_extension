// Mounted enemy candidate subclass: rf_bandit_pillager (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_bandit_pillager_warhorse <- ::inherit("scripts/entity/tactical/enemies/rf_bandit_pillager", {
    m = {
        PaleMountCandidateUnit = "rf_bandit_pillager",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.rf_bandit_pillager.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_bandit_pillager", "warhorse");
    }
});
