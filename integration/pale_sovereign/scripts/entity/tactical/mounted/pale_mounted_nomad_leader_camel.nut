// Mounted enemy candidate subclass: nomad_leader (camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_nomad_leader_camel <- ::inherit("scripts/entity/tactical/humans/nomad_leader", {
    m = {
        PaleMountCandidateUnit = "nomad_leader",
        PaleMountCandidateMount = "camel"
    },
    function create()
    {
        this.nomad_leader.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "nomad_leader", "camel");
    }
});
