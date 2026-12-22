// Mounted enemy candidate subclass: rf_zombie_orc_warlord (ironmane_rotten_boar).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_zombie_orc_warlord_ironmane_rotten_boar <- ::inherit("scripts/entity/tactical/enemies/rf_zombie_orc_warlord", {
    m = {
        PaleMountCandidateUnit = "rf_zombie_orc_warlord",
        PaleMountCandidateMount = "ironmane_rotten_boar"
    },
    function create()
    {
        this.rf_zombie_orc_warlord.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_zombie_orc_warlord", "ironmane_rotten_boar");
    }
});
