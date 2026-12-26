// Mounted enemy candidate subclass: rf_knight_anointed (royal_gryphon).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_knight_anointed_royal_gryphon <- ::inherit("scripts/entity/tactical/humans/rf_knight_anointed", {
    m = {
        PaleMountCandidateUnit = "rf_knight_anointed",
        PaleMountCandidateMount = "royal_gryphon"
    },
    function create()
    {
        this.rf_knight_anointed.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_knight_anointed", "royal_gryphon");
    }
});
