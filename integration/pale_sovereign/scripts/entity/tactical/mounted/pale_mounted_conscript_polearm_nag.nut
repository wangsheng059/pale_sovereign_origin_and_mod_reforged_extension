// Mounted enemy candidate subclass: conscript_polearm (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_conscript_polearm_nag <- ::inherit("scripts/entity/tactical/humans/conscript_polearm", {
    m = {
        PaleMountCandidateUnit = "conscript_polearm",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.conscript_polearm.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "conscript_polearm", "nag");
    }
});
