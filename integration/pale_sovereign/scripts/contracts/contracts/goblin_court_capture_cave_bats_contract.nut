this.goblin_court_capture_cave_bats_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="G4";
        this.fh_commission.create();
    }
});
