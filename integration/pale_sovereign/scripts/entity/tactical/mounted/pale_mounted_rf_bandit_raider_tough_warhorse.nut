// Mounted enemy candidate subclass: rf_bandit_raider_tough (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_bandit_raider_tough_warhorse <- ::inherit("scripts/entity/tactical/enemies/rf_bandit_raider_tough", {
    m = {
        PaleMountCandidateUnit = "rf_bandit_raider_tough",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.rf_bandit_raider_tough.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_bandit_raider_tough", "warhorse");
    }
});
