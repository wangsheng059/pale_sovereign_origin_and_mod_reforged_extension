// Mounted enemy candidate subclass: pale_crusader_paladin_exemplar (sanctum_pegasus).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_pale_crusader_paladin_exemplar_sanctum_pegasus <- ::inherit("scripts/entity/tactical/humans/pale_crusader_paladin_exemplar", {
    m = {
        PaleMountCandidateUnit = "pale_crusader_paladin_exemplar",
        PaleMountCandidateMount = "sanctum_pegasus"
    },
    function create()
    {
        this.pale_crusader_paladin_exemplar.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "pale_crusader_paladin_exemplar", "sanctum_pegasus");
    }
});
