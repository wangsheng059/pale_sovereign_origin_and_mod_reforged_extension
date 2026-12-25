// Mounted enemy candidate subclass: conscript (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_conscript_nag <- ::inherit("scripts/entity/tactical/humans/conscript", {
    m = {
        PaleMountCandidateUnit = "conscript",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.conscript.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "conscript", "nag");
    }
});
