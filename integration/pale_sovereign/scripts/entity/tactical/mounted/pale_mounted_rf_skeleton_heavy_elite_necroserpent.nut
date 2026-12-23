// Mounted enemy candidate subclass: rf_skeleton_heavy_elite (necroserpent).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_skeleton_heavy_elite_necroserpent <- ::inherit("scripts/entity/tactical/enemies/rf_skeleton_heavy_elite", {
    m = {
        PaleMountCandidateUnit = "rf_skeleton_heavy_elite",
        PaleMountCandidateMount = "necroserpent"
    },
    function create()
    {
        this.rf_skeleton_heavy_elite.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_skeleton_heavy_elite", "necroserpent");
    }
});
