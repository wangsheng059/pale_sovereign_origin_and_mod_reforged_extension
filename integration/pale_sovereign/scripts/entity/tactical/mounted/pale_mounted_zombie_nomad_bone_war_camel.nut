// Mounted enemy candidate subclass: zombie_nomad (bone_war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_zombie_nomad_bone_war_camel <- ::inherit("scripts/entity/tactical/enemies/zombie_nomad", {
    m = {
        PaleMountCandidateUnit = "zombie_nomad",
        PaleMountCandidateMount = "bone_war_camel"
    },
    function create()
    {
        this.zombie_nomad.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "zombie_nomad", "bone_war_camel");
    }
});
