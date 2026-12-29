this.hsc_front_broker_event <- ::inherit("scripts/events/hsc_front_event",{
    m={},
    function create()
    {
        this.m.Key="broker";
        this.hsc_front_event.create();
    }
});
