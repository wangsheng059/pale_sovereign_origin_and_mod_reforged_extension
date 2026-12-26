// Mounted enemy candidate subclass: rf_draugr_hero (dread_gryphon).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_draugr_hero_dread_gryphon <- ::inherit("scripts/entity/tactical/enemies/rf_draugr_hero", {
    m = {
        PaleMountCandidateUnit = "rf_draugr_hero",
        PaleMountCandidateMount = "dread_gryphon"
    },
    function create()
    {
        this.rf_draugr_hero.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_draugr_hero", "dread_gryphon");
    }
});
