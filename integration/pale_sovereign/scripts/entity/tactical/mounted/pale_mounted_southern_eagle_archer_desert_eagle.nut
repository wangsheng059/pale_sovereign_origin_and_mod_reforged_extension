this.pale_mounted_southern_eagle_archer_desert_eagle <- ::inherit("scripts/entity/tactical/enemies/southern_eagle_archer", {
    m={ PaleMountCandidateUnit="southern_eagle_archer", PaleMountCandidateMount="desert_eagle" },
    function create()
    {
        this.southern_eagle_archer.create();
        ::PaleSovereign.Mounts.Enemies.registerCandidate(this,"southern_eagle_archer","desert_eagle");
    }
});
