// Mounted enemy candidate subclass: nomad_leader (war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_nomad_leader_war_camel <- ::inherit("scripts/entity/tactical/humans/nomad_leader", {
    m = {
        PaleMountCandidateUnit = "nomad_leader",
        PaleMountCandidateMount = "war_camel"
    },
    function create()
    {
        this.nomad_leader.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "nomad_leader", "war_camel");
    }
});
