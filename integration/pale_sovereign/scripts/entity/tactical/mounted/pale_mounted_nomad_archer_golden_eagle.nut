// Mounted enemy candidate subclass: nomad_archer (golden_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_nomad_archer_golden_eagle <- ::inherit("scripts/entity/tactical/humans/nomad_archer", {
    m = {
        PaleMountCandidateUnit = "nomad_archer",
        PaleMountCandidateMount = "golden_eagle"
    },
    function create()
    {
        this.nomad_archer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "nomad_archer", "golden_eagle");
    }
});
