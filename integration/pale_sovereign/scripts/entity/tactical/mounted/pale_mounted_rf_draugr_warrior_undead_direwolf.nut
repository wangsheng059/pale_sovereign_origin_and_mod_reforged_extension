// Mounted enemy candidate subclass: rf_draugr_warrior (undead_direwolf).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_draugr_warrior_undead_direwolf <- ::inherit("scripts/entity/tactical/enemies/rf_draugr_warrior", {
    m = {
        PaleMountCandidateUnit = "rf_draugr_warrior",
        PaleMountCandidateMount = "undead_direwolf"
    },
    function create()
    {
        this.rf_draugr_warrior.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_draugr_warrior", "undead_direwolf");
    }
});
