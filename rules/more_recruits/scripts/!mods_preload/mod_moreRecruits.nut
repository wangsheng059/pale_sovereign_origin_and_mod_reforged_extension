// 城镇招募候选倍率（本地改写自“8倍招募新兵”）：模组设置里 1–10 倍可调，默认 5 倍。
// 新倍率在定居点下次刷新招募修正值时生效。
::MoreRecruits <- {
  ID = "mod_moreRecruits",
  Version = "2.0.0",
  Name = "更多招募新兵",
  Mod = null,
  Default = 5
};

::MoreRecruits.getMult <- function()
{
  try
  {
    if (::MoreRecruits.Mod != null)
      return ::MoreRecruits.Mod.ModSettings.getSetting("RecruitsMult").getValue().tofloat();
  }
  catch (e) {}
  return ::MoreRecruits.Default.tofloat();
};

::MoreRecruits.HooksMod <- ::Hooks.register(::MoreRecruits.ID, ::MoreRecruits.Version, ::MoreRecruits.Name);
::MoreRecruits.HooksMod.require(["mod_msu >= 1.7.0"]);
::MoreRecruits.HooksMod.queue(">mod_msu", function()
{
  ::MoreRecruits.Mod = ::MSU.Class.Mod(::MoreRecruits.ID, ::MoreRecruits.Version, ::MoreRecruits.Name);
  local page = ::MoreRecruits.Mod.ModSettings.addPage("General", "招募");
  page.addRangeSetting("RecruitsMult", ::MoreRecruits.Default, 1, 10, 1, "城镇招募候选倍率",
    "城镇酒馆可招募的新兵数量倍率。1 倍为原版，默认 5 倍。改动后在各定居点下次刷新时生效。");

  ::mods_hookNewObject("entity/world/settlement_modifiers", function(o) {
    o.RecruitsMult *= ::MoreRecruits.getMult();
    local reset = o.reset;
    o.reset = function()
    {
      reset();
      this.RecruitsMult *= ::MoreRecruits.getMult();
    }
  });
});

// Batch only the new recruit's synchronous initial skills and starting gear.
// Keep skill insertion, onAdded, equipment callbacks and the draft RNG intact.
::MoreRecruits.HooksMod.queue(">mod_msu", function()
{
  local recruits = null;
  local function buildBatch(owner, original, skills)
  {
    local previous = skills.update;
    local owned = skills.rawin("update");
    local pending = false;
    skills.update <- function() { pending = true; };
    local function restore()
    {
      if (owned) skills.update = previous;
      else delete skills.update;
    }
    local result = null;
    try { result = original.call(owner); }
    catch (err)
    {
      restore();
      throw err;
    }
    restore();
    if (pending) skills.update();
    return result;
  }

  ::MoreRecruits.HooksMod.hook("scripts/entity/world/settlement", function(q)
  {
    q.updateRoster = @(__original) function(_force = false)
    {
      local outer = recruits;
      recruits = {};
      local result = null;
      try { result = __original(_force); }
      catch (err)
      {
        recruits = outer;
        throw err;
      }
      recruits = outer;
      return result;
    };
  });
  ::MoreRecruits.HooksMod.hook("scripts/entity/tactical/player", function(q)
  {
    q.onInit = @(__original) function()
    {
      if (recruits == null || this.isInitialized()) return __original();
      recruits[this.m.Skills] <- true;
      return buildBatch(this, __original, this.m.Skills);
    };
  });
  ::MoreRecruits.HooksMod.hook("scripts/skills/backgrounds/character_background", function(q)
  {
    q.addEquipment = @(__original) function()
    {
      if (recruits == null || this.getContainer() == null) return __original();
      local skills = this.getContainer().getActor().m.Skills;
      if (!(skills in recruits)) return __original();
      return buildBatch(this, __original, skills);
    };
  });
}, ::Hooks.QueueBucket.VeryLate);
