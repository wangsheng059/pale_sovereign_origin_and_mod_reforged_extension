// Mounted enemy candidate subclass: rr_nomad_dervish (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_nomad_dervish_warhorse <- ::inherit("scripts/entity/tactical/enemies/rr_nomad_dervish", {
    m = {
        PaleMountCandidateUnit = "rr_nomad_dervish",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.rr_nomad_dervish.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_nomad_dervish", "warhorse");
    }
});
