// Mounted enemy candidate subclass: rr_nomad_sand_stalker (golden_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_nomad_sand_stalker_golden_eagle <- ::inherit("scripts/entity/tactical/enemies/rr_nomad_sand_stalker", {
    m = {
        PaleMountCandidateUnit = "rr_nomad_sand_stalker",
        PaleMountCandidateMount = "golden_eagle"
    },
    function create()
    {
        this.rr_nomad_sand_stalker.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_nomad_sand_stalker", "golden_eagle");
    }
});
