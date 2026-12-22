// Mounted enemy candidate subclass: rf_zombie_hero (rotten_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_zombie_hero_rotten_warhorse <- ::inherit("scripts/entity/tactical/enemies/rf_zombie_hero", {
    m = {
        PaleMountCandidateUnit = "rf_zombie_hero",
        PaleMountCandidateMount = "rotten_warhorse"
    },
    function create()
    {
        this.rf_zombie_hero.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_zombie_hero", "rotten_warhorse");
    }
});
