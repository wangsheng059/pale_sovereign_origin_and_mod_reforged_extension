// Mounted enemy candidate subclass: gladiator (camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_gladiator_camel <- ::inherit("scripts/entity/tactical/humans/gladiator", {
    m = {
        PaleMountCandidateUnit = "gladiator",
        PaleMountCandidateMount = "camel"
    },
    function create()
    {
        this.gladiator.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "gladiator", "camel");
    }
});
