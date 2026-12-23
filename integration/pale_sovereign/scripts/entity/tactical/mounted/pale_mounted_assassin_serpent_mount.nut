// Mounted enemy candidate subclass: assassin (serpent_mount).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_assassin_serpent_mount <- ::inherit("scripts/entity/tactical/humans/assassin", {
    m = {
        PaleMountCandidateUnit = "assassin",
        PaleMountCandidateMount = "serpent_mount"
    },
    function create()
    {
        this.assassin.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "assassin", "serpent_mount");
    }
});
