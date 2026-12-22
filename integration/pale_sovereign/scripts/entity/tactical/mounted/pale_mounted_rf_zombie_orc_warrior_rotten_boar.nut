// Mounted enemy candidate subclass: rf_zombie_orc_warrior (rotten_boar).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_zombie_orc_warrior_rotten_boar <- ::inherit("scripts/entity/tactical/enemies/rf_zombie_orc_warrior", {
    m = {
        PaleMountCandidateUnit = "rf_zombie_orc_warrior",
        PaleMountCandidateMount = "rotten_boar"
    },
    function create()
    {
        this.rf_zombie_orc_warrior.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_zombie_orc_warrior", "rotten_boar");
    }
});
