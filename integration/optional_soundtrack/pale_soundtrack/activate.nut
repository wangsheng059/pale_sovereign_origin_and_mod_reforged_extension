// Loaded by Pale Sovereign (or standalone) before the crusader faction registers its music.
if ("__PaleSoundtrackActivated" in ::getroottable())
    return;
::__PaleSoundtrackActivated <- true;

local M = ::Const.Music;
M.CultistTracks <- ["music/davkul_battle_01.ogg", "music/davkul_battle_02.ogg"];
M.CultistBossTracks <- ["music/davkul_legendary_boss.ogg"];
M.PaleCrusaderTracks <- ["music/pale_crusader_battle_01.ogg", "music/pale_crusader_battle_02.ogg"];
M.PaleCrusaderBossTracks <- ["music/pale_crusader_hq_boss.ogg"];
::include("pale_soundtrack/siege_music");
::include("pale_soundtrack/vanilla_reforged_music");
