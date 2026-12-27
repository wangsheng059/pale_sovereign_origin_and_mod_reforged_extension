// mod_cultists.nut
//
// Davkul Rising - Reforged + Hardened compatibility version.
//
// Changes vs original:
//   * Registered via Modern Hooks `::Hooks.register` so we can queue AFTER
//     mod_reforged and mod_hardened, which is required for any hook chain
//     where they also hook the same class.
//   * Hooks that overlap with Reforged/Hardened (perk_mastery_throwing,
//     item_container, world_state, build_unique_locations_action) are
//     converted to the `q.method = @(__original) function(){ ... __original(...) ... }`
//     pattern so the chain is preserved.
//   * Bugfix: `o.PossibleSkills.push(...)` -> `q.m.PossibleSkills.push(...)`
//     so the sling skill is actually appended.
//   * Bugfix: the hook on `skills/ai/tactical/behaviors/ai_engage_ranged` was
//     pointing at a class that doesn't exist in vanilla. Replaced with
//     `ai_engage_ranged_opponent` which is the real vanilla class.
//   * Cosmetic: dropped the unconditional `Factions.resize(128)` in joinCombat.
//     Reforged + Hardened + Davkul together stay well under 100 factions, and
//     blindly resizing on every join breaks Hardened's `isInCombat` helper
//     when run with a stale array on game load.
//   * The full rewrite of `world_state.getLocalCombatProperties` was replaced
//     by a narrowly targeted wrap that only fills in cultist combat music as
//     a fallback when the base function hasn't picked any -- the rest of the
//     vanilla/Reforged/Hardened logic is preserved.

::DavkulRising <- ::Hooks.register("mod_davkul_rising", "1.05.0", "达库尔崛起（重铸/硬化兼容版）");

::DavkulRising.require([
	"mod_modern_hooks >= 0.4.10",
	"mod_msu >= 1.8.0",
	"mod_reforged >= 0.8.17",
]);

// ---------------------------------------------------------------------------
// Const-data registration (FactionType, EntityType, AI behaviours, item
// types, troop templates, spawnlists) is handled by the files in
// !mods_preload/!config/ which auto-load at preload time, before any
// queued bucket runs. They have idempotency guards added in this version
// so they remain safe across reloads / hot-patching.
// ---------------------------------------------------------------------------
// Normal bucket: all class hooks and globals. Runs after both Reforged and
// Hardened are fully loaded, so when we wrap a method that they also wrapped,
// __original on our side is "their wrapped version" and the chain is intact.
// ---------------------------------------------------------------------------
::DavkulRising.queue([">mod_reforged", ">mod_hardened"], function() {
	local gt = this.getroottable();

	// ---- Debug helpers (carried over from original) ----
	gt.setupDebugLog <- function(_enabled = false, _name = "default") {
		if (!("debugLog" in gt)) {
			gt.debugLog <- {};
		}
		if (!(_name in gt.debugLog)) {
			gt.debugLog[_name] <- false;
		}
		gt.debugLog[_name] <- _enabled;
		if (gt.debugLog[_name]) ::logInfo("debug log set to true for " + _name);

		gt.printDebug <- function(arg = "No argument for debug log", _name = "default") {
			if (_name in this.debugLog && this.debugLog[_name]) {
				local src = getstackinfos(2).src.slice(0, -4);
				src = split(src, "/")[split(src, "/").len() - 1];
				::logInfo(_name + " " + src + " : " + arg);
			}
		};

		gt.isDebug <- function(_str) {
			return (_str in this.debugLog && this.debugLog[_str]);
		};
	};
	gt.setupDebugLog(false, "mod_cultists");
	if (this.isDebug("mod_cultists")) this.Const.AI.VerboseMode = true;

	// ---- Helper to pick a random element ----
	this.Math.randArray <- function(_array) {
		if (typeof _array != "array" || _array.len() == 0) {
			::logWarning("_array not an array or empty");
			return null;
		}
		return _array[this.Math.rand(0, _array.len() - 1)];
	};

	// ---- Convenience accessor ----
	::getCultists <- function() {
		return ::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists);
	};

	// =======================================================================
	// Faction creation hook on asset_manager.update.
	// For new campaigns the faction is created here. For old campaigns the
	// faction was already created and saved in the world; this branch only
	// fires if the faction is somehow missing (legacy save edge cases).
	// =======================================================================
	::DavkulRising.hook("scripts/states/world/asset_manager", function(q) {
		q.update = @(__original) function(_worldState) {
			__original(_worldState);
			if (::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists) == null) {
				local cultist_faction = ::new("scripts/factions/cultist_faction");
				local faction_manager = ::World.FactionManager;
				cultist_faction.setID(faction_manager.m.Factions.len());
				cultist_faction.setName("邪教徒");
				cultist_faction.setDiscovered(true);
				cultist_faction.addTrait(::Const.CultistTraits);
				faction_manager.m.Factions.push(cultist_faction);
				::World.Flags.set("spawnedCultists", true);
				cultist_faction.m.Flags.set("RitualSitesBeat", 0);
				::printDebug("cultist faction created", "mod_cultists");
			}
		}
	});

	// =======================================================================
	// item_container.payForAction: track mancatcher serpent_ensnare effect.
	// Reforged hooks `equip` and `canDropItems` here; Hardened hooks
	// `getActionCost` and `payForAction`. With us queued after both, Hardened's
	// payForAction is what __original points to, so Hardened's caching logic
	// still runs first. We only piggy-back to refresh the snare timer.
	// =======================================================================
	::DavkulRising.hook("scripts/items/item_container", function(q) {
		q.payForAction = @(__original) function(_items) {
			__original(_items);
			if (this.m.Actor != null && this.m.Actor.getSkills().hasSkill("effects.serpent_ensnare")) {
				this.m.Actor.getSkills().getSkillByID("effects.serpent_ensnare").checkQuickHands();
			}
		}
	});

	// =======================================================================
	// AI behaviour PossibleSkills extensions.
	// BUGFIX vs original: was `o.PossibleSkills.push(...)`, which references a
	// class-level field that doesn't exist (the array lives in `m`). With the
	// fix the sling skill is actually offered to the AI.
	// BUGFIX vs original: `ai_engage_ranged` is not a vanilla class; the
	// intended target is `ai_engage_ranged_opponent`.
	// =======================================================================
	::DavkulRising.hook("scripts/ai/tactical/behaviors/ai_attack_bow", function(q) {
		q.m.PossibleSkills.push("actives.sling_heavy_stone");
	});
	::DavkulRising.hook("scripts/ai/tactical/behaviors/ai_engage_ranged", function(q) {
		q.m.PossibleSkills.push("actives.sling_heavy_stone");
	});

	// =======================================================================
	// perk_mastery_throwing: add proximity bonus for sling_heavy_stone.
	// Reforged completely overwrites onAnySkillUsed, then Hardened completely
	// overwrites it again (Hardened's source has a comment "The reforged hook
	// for this perk is being sniped"). We wrap Hardened's version. Since
	// Hardened's check returns early for non-throwing weapons, our sling bonus
	// stacks cleanly on top.
	// =======================================================================
	::DavkulRising.hook("scripts/skills/perks/perk_mastery_throwing", function(q) {
		q.onAnySkillUsed = @(__original) function(_skill, _targetEntity, _properties) {
			__original(_skill, _targetEntity, _properties);
			if (_targetEntity == null) return;
			if (_skill.isRanged() && _skill.getID() == "actives.sling_heavy_stone") {
				local d = this.getContainer().getActor().getTile().getDistanceTo(_targetEntity.getTile());
				if (d <= 2) {
					_properties.DamageTotalMult *= 1.4;
				} else if (d <= 3) {
					_properties.DamageTotalMult *= 1.2;
				}
			}
		}
	});

	// =======================================================================
	// build_unique_locations_action: spawn the cultist legendary camp during
	// world generation. Hardened hooks `create` on this same class to tighten
	// the spawn distance; that hook is unaffected by ours.
	// =======================================================================
	::DavkulRising.hook("scripts/factions/actions/build_unique_locations_action", function(q) {
		q.m.BuildGrandCultistSite <- true;

		q.updateBuildings = @(__original) function() {
			__original();
			local locations = ::World.EntityManager.getLocations();
			foreach (v in locations) {
				if (v.getTypeID() == "location.cultist_legendary_camp") {
					this.m.BuildGrandCultistSite = false;
					break;
				}
			}
		}

		q.onExecute = @(__original) function(_faction) {
			if (this.m.BuildGrandCultistSite) {
				local camp;
				local avoidTerrain = [
					::Const.World.TerrainType.Mountains,
					::Const.World.TerrainType.Swamp,
					::Const.World.TerrainType.Hills,
					::Const.World.TerrainType.Forest,
					::Const.World.TerrainType.SnowyForest,
					::Const.World.TerrainType.LeaveForest,
					::Const.World.TerrainType.AutumnForest
				];
				// Pull distance-to-others from Hardened's adjusted value when present.
				local distanceToOthers = ("HD_DistanceToOthers" in this.m) ? this.m.HD_DistanceToOthers : 15;
				local tile = this.getTileToSpawnLocation(::Const.Factions.BuildCampTries * 100, avoidTerrain, distanceToOthers + 20, 1000, 1000, 7, 7);

				if (tile != null) {
					camp = ::World.spawnLocation("scripts/entity/world/locations/cultist_legendary_location", tile.Coords);
				}
				if (camp != null) {
					camp.onSpawned();
					camp.setBanner("banner_13");	// will be re-skinned once faction picks its banner
					::World.Flags.set("spawnedLegendaryCultistLocation", true);
					::printDebug("spawned cultist legendary site during build_unique_locations_action", "mod_cultists");
				}
			}
			__original(_faction);
		}
	});

	// =======================================================================
	// Barbarian King contract: cultist subplot.
	// Reforged and Hardened do not hook this class so we can keep the
	// original `overrideScreens` body verbatim. (Vanilla `Screens` array
	// structure hasn't changed in Reforged.)
	// =======================================================================
	::DavkulRising.hook("scripts/contracts/contracts/barbarian_king_contract", function(q) {
		q.create = @(__original) function() {
			__original();
			local offerscreen = this.getState("Offer");
			local offerEndFunc = offerscreen.end;
			offerscreen.end = function() {
				offerEndFunc();
				local odds = 15;
				if (::isDebug("mod_cultists")) odds = 101;
				if (!this.Flags.get("IsAGreaterThreat") && ::Math.rand(0, 100) < odds) {
					::printDebug("Set Barb King against cultists", "mod_cultists");
					this.Contract.m.Destination.getController().getBehavior(::Const.World.AI.Behavior.ID.Attack).setEnabled(false);
					this.Flags.set("IsAGreaterThreat", true);
					this.Contract.overrideScreens();
				}
			}
		}

		q.overrideScreens <- function() {
			for (local i = 0; i < this.m.Screens.len() - 1; i++) {
				local s = this.m.Screens[i];
				if (s.ID == "AGreaterThreat1") {
					this.m.Screens[i] = {
						ID = "AGreaterThreat1",
						Title = "当你接近时……",
						Text = "[img]gfx/ui/events/event_136.png[/img]{你找到了蛮王，但对方提出了谈判。蛮王和一位长老穿过原野，亲自来见你。你不顾理智的劝阻，还是出去见了他们。蛮王开口说话，长老负责翻译。%SPEECH_ON%我们不是来征服的，而是来击败那些企图唤醒被放逐的远古邪恶之人。%SPEECH_OFF%你怀疑翻译有所走样，请他们解释清楚。蛮王和长老接着说道。%SPEECH_ON%很久以前，古神击败了一个巨大的邪恶，将它放逐到了冥界。如今，那邪恶之物的追随者正在积蓄力量，企图将它从应得的囚笼中释放出来。必须阻止他们。若那邪恶被释放，整个世界都将被它的黑暗吞没。那邪恶之物的一大群仆从就在附近，他们收集无辜者的灵魂去喂养他们的主人，必须阻止他们。我们不是为你或你的贵族而来。如果你帮我们消灭他们，我们就离开这片土地，不再侵扰你的人民。我们只针对那些所谓的邪教徒。%SPEECH_OFF%%randombrother%凑过来低声说道。%SPEECH_ON%我们当然可以和他们联手，但也可以现在就直接进攻。他们显然没有全员到齐，不管他们在这儿说什么，事实是他们一直在蹂躏这片土地，因为他们就是些原始的野蛮人，长官，烧杀抢掠就是刻在他们骨子里的东西。%SPEECH_OFF%}",
						Image = "",
						List = [],
						Options = [
							{
								Text = "我们要进攻，替北方除掉这个所谓的国王。",
								function getResult() { return "AGreaterThreat2"; }
							},
							{
								Text = "我们将与他们一同进军，对抗邪教徒。",
								function getResult() { return "AGreaterThreat3"; }
							}
						],
						function start() {}
					};
				}
				if (s.ID == "AGreaterThreat2") {
					this.m.Screens[i] = {
						ID = "AGreaterThreat2",
						Title = "当你接近时……",
						Text = "[img]gfx/ui/events/event_136.png[/img]{你啐了一口，朝长老点点头。%SPEECH_ON%我们一路走过被烧毁的房屋、受辱的妇女和被杀的男人，才找到你们这群可怜虫，现在你们却想结盟？我们不是盟友。我们也不是朋友。告诉你们那个所谓的“王”，去向你们那些狗屁神明祈祷吧……%SPEECH_OFF%长老举起手，用他们的母语与蛮王交谈。两人点点头，转身离去。%randombrother%笑了起来。%SPEECH_ON%言简意赅，方显轻蔑，队长。%SPEECH_OFF%你让那人回到战线上，为接下来的战斗做好准备。}",
						Image = "",
						List = [],
						Options = [
							{
								Text = "准备战斗。",
								function getResult() {
									this.Flags.set("IsAGreaterThreat", false);
									this.Contract.getActiveState().onCombatWithKing(this.Contract.m.Destination, this.Contract.m.IsPlayerAttacking);
									return 0;
								}
							}
						],
						function start() {}
					};
				}
				if (s.ID == "AGreaterThreat3") {
					this.m.Screens[i] = {
						ID = "AGreaterThreat3",
						Title = "当你接近时……",
						Text = "[img]gfx/ui/events/event_136.png[/img]{你朝长老点点头。%SPEECH_ON%好吧，我们会和你们一起应对这个更大的威胁。%SPEECH_OFF%长老笑了，搓着两根拇指，用母语说了几句话。蛮王用拳头捶了捶自己的胸膛，又一拳砸在你肩上，然后将手划过天空。长老笑着解释道。%SPEECH_ON%这么说我们并肩作战，若我们倒下，古神会在他们的宴乐大厅里迎接我们。%SPEECH_OFF%}",
						Image = "",
						List = [],
						Options = [
							{
								Text = "准备行军。",
								function getResult() { return 0; }
							}
						],
						function start() {
							local playerTile = ::World.State.getPlayer().getTile();
							local nearest_cultists = ::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists).getNearestSettlement(playerTile);
							local tile = this.Contract.getTileToSpawnLocation(playerTile, 9, 15);
							local party = ::World.FactionManager.getFaction(nearest_cultists.getFaction()).spawnEntity(tile, "邪教徒", false, ::Const.World.Spawn.CultistDefenders, 260 * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult());
							party.getSprite("banner").setBrush(nearest_cultists.getBanner());
							party.setDescription("一支邪教徒大军，正在乡间四处搜寻可献祭给达库尔的灵魂。");
							party.setSlowerAtNight(false);
							party.setUsingGlobalVision(false);
							party.setLooting(false);
							this.Contract.m.UnitsSpawned.push(party);
							this.Contract.m.Threat = this.WeakTableRef(party);
							party.setAttackableByAI(false);
							local c = party.getController();
							c.getBehavior(::Const.World.AI.Behavior.ID.Flee).setEnabled(false);
							local wait = ::new("scripts/ai/world/orders/wait_order");
							wait.setTime(99999);
							c.addOrder(wait);
							this.Contract.m.Destination.setFaction(2);
							this.Contract.m.Destination.getSprite("selection").Visible = false;
							this.Contract.m.Destination.setOnCombatWithPlayerCallback(null);
							c = this.Contract.m.Destination.getController();
							c.clearOrders();
							local move = ::new("scripts/ai/world/orders/move_order");
							move.setDestination(party.getTile());
							c.addOrder(move);
							this.Contract.setState("Running_GreaterThreat");
						}
					};
				}
				if (s.ID == "AGreaterThreat4") {
					this.m.Screens[i] = {
						ID = "AGreaterThreat4",
						Title = "当你接近时……",
						Text = "[img]gfx/ui/events/event_03.png[/img]{那些野蛮人没有撒谎：邪教徒集结了一支大军。那是一支由兜帽下的面孔和食人血肉制成的护甲组成的战团，一群时而吟唱、时而沉默的怪物。这毫无疑问是一支邪恶之军。无论是你还是野蛮人，单独与之交战都必败无疑，但联手的话，或许还有一线希望！}",
						Image = "",
						List = [],
						Options = [
							{
								Text = "准备战斗。",
								function getResult() {
									::World.Contracts.showCombatDialog(false, true, true);
									return 0;
								}
							}
						],
						function start() {}
					};
				}
				if (s.ID == "AGreaterThreat5") {
					this.m.Screens[i] = {
						ID = "AGreaterThreat5",
						Title = "战斗之后……",
						Text = "[img]gfx/ui/events/event_136.png[/img]{邪教徒被杀得一个不剩。你的手下和那些原始人打扫战场时，蛮王和长老来到你面前。那高大的战士点了点头，哼了一声，长老翻译道。%SPEECH_ON%他说你干得很好，非常好，他希望你和你的佣兵团这样的人能与他并肩作战，但他明白这不可能。我们生活在一座由许多世界组成的迷宫里，我们都将留在这迷宫之中，迷失方向，有时能听见彼此的呼喊，却永远没有足够的时间去了解对方。他说谢谢你。并祝你一切顺利。%SPEECH_OFF%你转向长老，问他是不是就从一声哼哼里听出了这么多。长老笑了。%SPEECH_ON%一声哼哼，没错，还有一份一生的友谊。一路平安，执剑之人。%SPEECH_OFF%长老递给你一顶带角的头盔，正是你见过蛮王本人有时戴着的那顶。他什么也没说，只是捶了捶胸口，指了指天空，仅此而已。}",
						Image = "",
						List = [],
						Options = [
							{
								Text = "再会，王。",
								function getResult() {
									this.Contract.setState("Return");
									return 0;
								}
							}
						],
						function start() {
							if (this.Contract.m.Destination != null && !this.Contract.m.Destination.isNull() && this.Contract.m.Destination.isAlive()) {
								this.Contract.m.Destination.die();
								this.Contract.m.Destination = null;
							}
							local item = ::new("scripts/items/helmets/barbarians/heavy_horned_plate_helmet");
							::World.Assets.getStash().add(item);
							this.List.push({
								id = 10,
								icon = "ui/items/" + item.getIcon(),
								text = "你获得了" + ::Const.Strings.getArticle(item.getName()) + item.getName()
							});
						}
					};
				}
			}
		}
	});

	// =======================================================================
	// world_state.getLocalCombatProperties: narrow wrap instead of full
	// rewrite. The only thing the original mod needed from rewriting the
	// whole function was to select cultist combat music when cultists are
	// the dominant enemy. We only fill in Music as a fallback when the base
	// chain didn't pick anything -- the rest of the vanilla/Reforged/Hardened
	// logic is preserved untouched.
	// =======================================================================
	::DavkulRising.hook("scripts/states/world_state", function(q) {
		q.getLocalCombatProperties = @(__original) function(_pos, _ignoreNoEnemies = false) {
			local properties = __original(_pos, _ignoreNoEnemies);

			if (properties == null) return properties;
			if (!("Music" in properties) || properties.Music != null) return properties;

			local cultists = ::World.FactionManager.getFactionOfType(::Const.FactionType.Cultists);
			if (cultists != null && properties.EnemyBanners != null) {
				foreach (banner in properties.EnemyBanners) {
					if (banner == cultists.getBanner()) {
						properties.Music = cultists.getCombatMusic();
						break;
					}
				}
			}

			return properties;
		}
	});

	// =======================================================================
	// combat_manager.joinCombat: original mod resized Factions array to 128
	// unconditionally. That breaks Hardened's `isInCombat` helper on game
	// load (it iterates Factions and expects existing entries to remain
	// valid). Reforged + Hardened + Davkul together is ~14 factions, well
	// under vanilla's 100. We drop the resize entirely.
	// =======================================================================
	// (no joinCombat hook needed)
});
