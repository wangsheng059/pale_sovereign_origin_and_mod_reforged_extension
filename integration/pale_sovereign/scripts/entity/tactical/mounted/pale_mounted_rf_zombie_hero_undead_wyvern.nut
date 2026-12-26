// Mounted enemy candidate subclass: rf_zombie_hero (undead_wyvern).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_zombie_hero_undead_wyvern <- ::inherit("scripts/entity/tactical/enemies/rf_zombie_hero", {
    m = {
        PaleMountCandidateUnit = "rf_zombie_hero",
        PaleMountCandidateMount = "undead_wyvern"
    },
    function create()
    {
        this.rf_zombie_hero.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_zombie_hero", "undead_wyvern");
    }
});
