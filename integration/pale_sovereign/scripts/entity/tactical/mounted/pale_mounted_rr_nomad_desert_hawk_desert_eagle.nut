// Mounted enemy candidate subclass: rr_nomad_desert_hawk (desert_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_nomad_desert_hawk_desert_eagle <- ::inherit("scripts/entity/tactical/enemies/rr_nomad_desert_hawk", {
    m = {
        PaleMountCandidateUnit = "rr_nomad_desert_hawk",
        PaleMountCandidateMount = "desert_eagle"
    },
    function create()
    {
        this.rr_nomad_desert_hawk.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_nomad_desert_hawk", "desert_eagle");
    }
});
