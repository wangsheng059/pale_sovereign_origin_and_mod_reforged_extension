// Mounted enemy candidate subclass: rf_skeleton_medium_elite (bone_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_skeleton_medium_elite_bone_warhorse <- ::inherit("scripts/entity/tactical/enemies/rf_skeleton_medium_elite", {
    m = {
        PaleMountCandidateUnit = "rf_skeleton_medium_elite",
        PaleMountCandidateMount = "bone_warhorse"
    },
    function create()
    {
        this.rf_skeleton_medium_elite.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_skeleton_medium_elite", "bone_warhorse");
    }
});
