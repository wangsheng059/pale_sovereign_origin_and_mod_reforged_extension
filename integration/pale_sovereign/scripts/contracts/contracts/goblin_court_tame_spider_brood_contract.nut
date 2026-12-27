this.goblin_court_tame_spider_brood_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C1";
        this.fh_commission.create();
    }
});
