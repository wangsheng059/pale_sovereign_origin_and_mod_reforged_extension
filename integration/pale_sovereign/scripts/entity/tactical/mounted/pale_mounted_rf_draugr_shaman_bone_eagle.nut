// Mounted enemy candidate subclass: rf_draugr_shaman (bone_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_draugr_shaman_bone_eagle <- ::inherit("scripts/entity/tactical/enemies/rf_draugr_shaman", {
    m = {
        PaleMountCandidateUnit = "rf_draugr_shaman",
        PaleMountCandidateMount = "bone_eagle"
    },
    function create()
    {
        this.rf_draugr_shaman.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_draugr_shaman", "bone_eagle");
    }
});
