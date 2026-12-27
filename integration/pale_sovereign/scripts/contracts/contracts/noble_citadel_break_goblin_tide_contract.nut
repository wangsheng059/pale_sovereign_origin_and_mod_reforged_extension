this.noble_citadel_break_goblin_tide_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C4";
        this.fh_commission.create();
    }
});
