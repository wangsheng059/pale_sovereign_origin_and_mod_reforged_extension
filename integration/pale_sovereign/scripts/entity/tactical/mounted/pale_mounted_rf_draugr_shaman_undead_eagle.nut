// Mounted enemy candidate subclass: rf_draugr_shaman (undead_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_draugr_shaman_undead_eagle <- ::inherit("scripts/entity/tactical/enemies/rf_draugr_shaman", {
    m = {
        PaleMountCandidateUnit = "rf_draugr_shaman",
        PaleMountCandidateMount = "undead_eagle"
    },
    function create()
    {
        this.rf_draugr_shaman.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_draugr_shaman", "undead_eagle");
    }
});
