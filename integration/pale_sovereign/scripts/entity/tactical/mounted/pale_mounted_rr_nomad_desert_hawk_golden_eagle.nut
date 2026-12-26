// Mounted enemy candidate subclass: rr_nomad_desert_hawk (golden_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_nomad_desert_hawk_golden_eagle <- ::inherit("scripts/entity/tactical/enemies/rr_nomad_desert_hawk", {
    m = {
        PaleMountCandidateUnit = "rr_nomad_desert_hawk",
        PaleMountCandidateMount = "golden_eagle"
    },
    function create()
    {
        this.rr_nomad_desert_hawk.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_nomad_desert_hawk", "golden_eagle");
    }
});
