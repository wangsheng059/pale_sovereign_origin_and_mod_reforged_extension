// Mounted enemy candidate subclass: rr_nomad_dervish (tamed_hyena).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_nomad_dervish_tamed_hyena <- ::inherit("scripts/entity/tactical/enemies/rr_nomad_dervish", {
    m = {
        PaleMountCandidateUnit = "rr_nomad_dervish",
        PaleMountCandidateMount = "tamed_hyena"
    },
    function create()
    {
        this.rr_nomad_dervish.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_nomad_dervish", "tamed_hyena");
    }
});
