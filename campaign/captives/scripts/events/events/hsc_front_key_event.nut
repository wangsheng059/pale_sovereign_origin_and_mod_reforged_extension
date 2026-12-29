this.hsc_front_key_event <- ::inherit("scripts/events/hsc_front_event",{
    m={},
    function create()
    {
        this.m.Key="key";
        this.hsc_front_event.create();
    }
});
