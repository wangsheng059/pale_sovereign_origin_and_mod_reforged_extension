// Mounted enemy candidate subclass: executioner (serpent_mount).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_executioner_serpent_mount <- ::inherit("scripts/entity/tactical/humans/executioner", {
    m = {
        PaleMountCandidateUnit = "executioner",
        PaleMountCandidateMount = "serpent_mount"
    },
    function create()
    {
        this.executioner.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "executioner", "serpent_mount");
    }
});
