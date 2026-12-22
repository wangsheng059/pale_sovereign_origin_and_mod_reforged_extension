// Mounted enemy candidate subclass: executioner (war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_executioner_war_camel <- ::inherit("scripts/entity/tactical/humans/executioner", {
    m = {
        PaleMountCandidateUnit = "executioner",
        PaleMountCandidateMount = "war_camel"
    },
    function create()
    {
        this.executioner.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "executioner", "war_camel");
    }
});
