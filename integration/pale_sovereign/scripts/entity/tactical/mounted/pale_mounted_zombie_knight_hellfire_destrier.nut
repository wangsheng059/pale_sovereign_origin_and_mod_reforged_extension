// Mounted enemy candidate subclass: zombie_knight (hellfire_destrier).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_zombie_knight_hellfire_destrier <- ::inherit("scripts/entity/tactical/enemies/zombie_knight", {
    m = {
        PaleMountCandidateUnit = "zombie_knight",
        PaleMountCandidateMount = "hellfire_destrier"
    },
    function create()
    {
        this.zombie_knight.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "zombie_knight", "hellfire_destrier");
    }
});
