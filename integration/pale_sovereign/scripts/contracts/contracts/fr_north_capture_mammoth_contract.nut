this.fr_north_capture_mammoth_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n2";
        this.fh_frontier_commission.create();
    }
});
