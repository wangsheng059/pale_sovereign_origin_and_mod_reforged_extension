// Mounted enemy candidate subclass: nomad_outlaw (war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_nomad_outlaw_war_camel <- ::inherit("scripts/entity/tactical/humans/nomad_outlaw", {
    m = {
        PaleMountCandidateUnit = "nomad_outlaw",
        PaleMountCandidateMount = "war_camel"
    },
    function create()
    {
        this.nomad_outlaw.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "nomad_outlaw", "war_camel");
    }
});
