// Mounted enemy candidate subclass: gladiator (serpent_mount).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_gladiator_serpent_mount <- ::inherit("scripts/entity/tactical/humans/gladiator", {
    m = {
        PaleMountCandidateUnit = "gladiator",
        PaleMountCandidateMount = "serpent_mount"
    },
    function create()
    {
        this.gladiator.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "gladiator", "serpent_mount");
    }
});
