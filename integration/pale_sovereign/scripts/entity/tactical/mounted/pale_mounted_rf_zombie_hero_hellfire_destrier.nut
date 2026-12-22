// Mounted enemy candidate subclass: rf_zombie_hero (hellfire_destrier).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_zombie_hero_hellfire_destrier <- ::inherit("scripts/entity/tactical/enemies/rf_zombie_hero", {
    m = {
        PaleMountCandidateUnit = "rf_zombie_hero",
        PaleMountCandidateMount = "hellfire_destrier"
    },
    function create()
    {
        this.rf_zombie_hero.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_zombie_hero", "hellfire_destrier");
    }
});
