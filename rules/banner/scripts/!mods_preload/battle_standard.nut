// Configurable player battle standard enhancement (70-90 damage + Reap skill).
local mod = ::Hooks.register("battle_standard", "1.1.0", "战旗增强");
mod.require("mod_modern_hooks", "mod_msu", "mod_local_rules");

local queueDeps = [">mod_reforged", ">mod_msu", ">mod_local_rules"];
if (::Hooks.hasMod("bbfusion_framework"))
	queueDeps.push(">bbfusion_framework");

mod.queue(queueDeps, function()
{
	mod.hook("scripts/items/tools/player_banner", function(q)
	{
		q.m.BGP_OrigDamageMin <- 50;
		q.m.BGP_OrigDamageMax <- 70;
		q.m.BGP_ReapSkill <- null;

		q.BGP_syncBannerBuff <- function( _forceEnabled = null )
		{
			local enabled = _forceEnabled != null ? _forceEnabled : ::BGP.getSetting("BGP_BannerBuff", true);
			local targetMin = enabled ? 70 : this.m.BGP_OrigDamageMin;
			local targetMax = enabled ? 90 : this.m.BGP_OrigDamageMax;

			// Sync BBFusion base-damage snapshot too (fixes pale_battle_standard old saves cached at 50-70
			// while preserving any Magic/Rare/Unique/Legendary BBFusion damage affix rolls).
			if (this.m.rawin("BBF_BaseRegularDamage") && this.m.rawin("BBF_BaseRegularDamageMax"))
			{
				if (this.m.BBF_BaseRegularDamage != targetMin || this.m.BBF_BaseRegularDamageMax != targetMax)
				{
					local dMin = this.m.RegularDamage - this.m.BBF_BaseRegularDamage;
					local dMax = this.m.RegularDamageMax - this.m.BBF_BaseRegularDamageMax;
					this.m.BBF_BaseRegularDamage = targetMin;
					this.m.BBF_BaseRegularDamageMax = targetMax;
					this.m.RegularDamage = targetMin + dMin;
					this.m.RegularDamageMax = targetMax + dMax;
				}
			}
			else
			{
				this.m.RegularDamage = targetMin;
				this.m.RegularDamageMax = targetMax;
			}

			local container = this.getContainer();
			local actor = container == null ? null : container.getActor();
			local isEquippedMainhand = actor != null && !::MSU.isNull(actor)
				&& actor.getItems() != null && actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == this;

			if (!isEquippedMainhand)
				return;

			if (enabled)
			{
				// Wait until vanilla player_banner.onEquip() has added actives.impale so impale stays Skill 1 and reap is always Skill 2.
				local impale = actor.getSkills().getSkillByID("actives.impale");
				if (impale == null)
					return;

				local reap = actor.getSkills().getSkillByID("actives.reap");
				if (reap == null)
				{
					reap = ::new("scripts/skills/actives/reap_skill");
					this.m.BGP_ReapSkill = ::MSU.asWeakTableRef(reap);
					if (reap.m.Order <= impale.m.Order)
						reap.m.Order = impale.m.Order + 1;
					this.addSkill(reap);
				}
				else
				{
					if (this.m.BGP_ReapSkill == null || ::MSU.isNull(this.m.BGP_ReapSkill))
						this.m.BGP_ReapSkill = ::MSU.asWeakTableRef(reap);
					if (reap.m.Order <= impale.m.Order)
					{
						reap.m.Order = impale.m.Order + 1;
						try { actor.getSkills().m.Skills.sort(actor.getSkills().onSortByOrder); } catch (eSort) {}
					}
				}

				// Keep SkillPtrs ordered [..., impale, reap, ...] so Reforged item tooltips also list Impale before Reap on existing saves.
				local impIdx = this.m.SkillPtrs.find(impale);
				local reapIdx = this.m.SkillPtrs.find(reap);
				if (impIdx != null && reapIdx != null && reapIdx < impIdx)
				{
					this.m.SkillPtrs.remove(reapIdx);
					impIdx = this.m.SkillPtrs.find(impale);
					this.m.SkillPtrs.insert(impIdx + 1, reap);
				}
			}
			else if (this.m.BGP_ReapSkill != null && !::MSU.isNull(this.m.BGP_ReapSkill))
			{
				local reap = this.m.BGP_ReapSkill.get();
				this.m.BGP_ReapSkill = null;
				local idx = this.m.SkillPtrs.find(reap);
				if (idx != null)
					this.m.SkillPtrs.remove(idx);
				try { actor.getSkills().remove(reap); } catch (e) {}
			}
		};

		q.create = @(__original) function()
		{
			__original();
			this.m.BGP_OrigDamageMin = this.m.RegularDamage;
			this.m.BGP_OrigDamageMax = this.m.RegularDamageMax;
			if (::BGP.getSetting("BGP_BannerBuff", true))
			{
				this.m.RegularDamage = 70;
				this.m.RegularDamageMax = 90;
			}
		};

		q.getTooltip = @(__original) function()
		{
			this.BGP_syncBannerBuff();
			return __original();
		};

		q.onEquip = @(__original) function()
		{
			this.m.BGP_ReapSkill = null;
			__original();
			this.BGP_syncBannerBuff();
		};

		q.onUnequip = @(__original) function()
		{
			this.m.BGP_ReapSkill = null;
			__original();
		};

		q.onUpdateProperties = @(__original) function( _properties )
		{
			this.BGP_syncBannerBuff();
			__original(_properties);
		};
	});
});
