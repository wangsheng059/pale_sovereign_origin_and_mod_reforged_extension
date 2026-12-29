// Human Slave Capture. Keep the registry ID and public item callbacks stable.
::include("mod_hsc/config");
::include("mod_hsc/settings");
::include("mod_hsc/backgrounds");
::include("mod_hsc/capture");
::include("mod_hsc/recruitment");
::include("mod_hsc/settlement");
::include("mod_hsc/trial_roster");
::include("mod_hsc/trial_champions");
::include("mod_hsc/trial_battle");
::include("mod_hsc/event_effects");
::include("mod_hsc/inventory");
::include("mod_hsc/event_battles");
::include("mod_hsc/interrogation");
::include("mod_hsc/frontier_identity");
::include("mod_hsc/frontier_events");
::include("mod_hsc/frontier_choices");
::include("mod_hsc/hooks");
::HumanSlaveCapture.Pending = ::AC.Claims.Pending;
local H = ::HumanSlaveCapture;
local mod = ::Hooks.register(H.ID, H.Version, H.DisplayName);
mod.require(["mod_msu", "mod_AC"]);
H.registerHooks(mod);
mod.queue([">mod_msu", ">mod_AC"], function()
{
    H.registerMSU();
}, ::Hooks.QueueBucket.VeryLate);
::Hooks.registerJS("ui/mods/hsc_slave_capture.js");
