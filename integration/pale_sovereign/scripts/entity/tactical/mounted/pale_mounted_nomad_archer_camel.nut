// Mounted enemy candidate subclass: nomad_archer (camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_nomad_archer_camel <- ::inherit("scripts/entity/tactical/humans/nomad_archer", {
    m = {
        PaleMountCandidateUnit = "nomad_archer",
        PaleMountCandidateMount = "camel"
    },
    function create()
    {
        this.nomad_archer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "nomad_archer", "camel");
    }
});
