// Mounted enemy candidate subclass: rf_squire (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_squire_warhorse <- ::inherit("scripts/entity/tactical/humans/rf_squire", {
    m = {
        PaleMountCandidateUnit = "rf_squire",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.rf_squire.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_squire", "warhorse");
    }
});
