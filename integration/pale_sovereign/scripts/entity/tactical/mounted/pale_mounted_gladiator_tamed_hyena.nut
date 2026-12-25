// Mounted enemy candidate subclass: gladiator (tamed_hyena).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_gladiator_tamed_hyena <- ::inherit("scripts/entity/tactical/humans/gladiator", {
    m = {
        PaleMountCandidateUnit = "gladiator",
        PaleMountCandidateMount = "tamed_hyena"
    },
    function create()
    {
        this.gladiator.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "gladiator", "tamed_hyena");
    }
});
