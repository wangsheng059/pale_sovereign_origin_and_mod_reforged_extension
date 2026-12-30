#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Automated test runner & verifier for the Pale Sovereign Cavalry System (Section 12 & 12.2).

Safety Redlines:
  1. Never launches bb-launcher-gog.exe or writes into data\\ during --list / --compile-check / --dry-run.
  2. Every test .nut script MUST explicitly nullify world_state.autosave & saveCampaign.
  3. During real-game runs (--group / --all), snapshots SHA-256 of Documents\\Battle Brothers\\savegames\\*.sav
     (ignoring MSU#mod_msu#StoredModUpdates.sav) and config.cfg before each group and verifies zero drift after.
  4. Moves temporary data\\z_tmp_cavalry_test_*.zip archives to the Windows Recycle Bin in try...finally
     (never hard-deletes) and verifies data\\ strictly returns to the original package set.

A watchdog interruption can retry once. Script and assertion failures are final. Each verdict is
kept in dist/cavalry_tests.json with the commit and packages it belongs to (--status prints it).
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes as wt
import hashlib
import io
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import zipfile
from collections import deque
from datetime import datetime

ROOT = pathlib.Path(r"D:\Battle Brothers V1.5.2.3")
DATA_DIR = ROOT / "data"
LAUNCHER_EXE = ROOT / "bb-launcher-gog.exe"
TESTS_DIR = pathlib.Path(__file__).resolve().parent
DOCS_BB_DIR = pathlib.Path.home() / "Documents" / "Battle Brothers"
LOG_PATH = DOCS_BB_DIR / "log.html"
SAVE_DIR = DOCS_BB_DIR / "savegames"
CONFIG_PATH = DOCS_BB_DIR / "config.cfg"
SQ_EXE = pathlib.Path(
    r"C:\Users\61014\Documents\Codex\2026-12-11\rust-state-rs-policy-rs-bgp"
    r"\work\gen88_dec14_state4\squirrel-3.2\sq.exe"
)

MOD_SRC = TESTS_DIR.parents[1]
RESULTS_PATH = MOD_SRC / "dist" / "cavalry_tests.json"
DEFAULT_TIMEOUT = 420

IGNORED_SAVE_NAMES = {"MSU#mod_msu#StoredModUpdates.sav"}
def expected_package_count(data):
    # The distributed game has 18 required ZIPs and two independent music options.
    legacy = "Historical_Music_and_Audio_v1.4-史诗感音乐包.zip"
    return 18 + sum((data / name).is_file() for name in (legacy, "亡灵主宰音乐包.zip", "zz_local_soundtrack.zip"))


EXPECTED_OFFICIAL_ZIP_COUNT = expected_package_count(DATA_DIR)

GROUPS = {
    "g1a": {
        "file": "g1a_core_charge_split.nut",
        "title": "P1 Core: Charge, Ram, Split, Dismount, Lock, Light/Heavy, Archery, Weight & Saddle Thresholds",
    },
    "g1b": {
        "file": "g1b_core_anticav_nets.nut",
        "title": "P1 Core: Anti-Cavalry, Brace, Slay Mount, Pincer, Hunt, Post-Ram Recheck & Nets",
    },
    "g2": {
        "file": "g2_content_economy.nut",
        "title": "P2 Content: 34 Mounts, 14 Armors, Economy, Forge, Shops, Bone-Binding, Perks & Spectral Knight",
    },
    "g3": {
        "file": "g3_raise_bind_tame.nut",
        "title": "P2 Raise/Bind/Tame: Single-Entry Raise, Dual-Death Rollback, Temp Mount Guard, Soul Bind & Command",
    },
    "g4": {
        "file": "g4_coffins_pets_care.nut",
        "title": "P2 Coffins & Pets: Lich 5-Group Goods, 64 Prototypes, No Nesting, Twin Chain, Rescale & Daily Care",
    },
    "g5": {
        "file": "g5_enemy_spawns_boss.nut",
        "title": "P4 Enemies: Day Gates (<50/50-99/100+), 25%/40% Caps, Overweight Walk, Save No-Reroll, 6 Formations & HQ Unicorn",
    },
    "g6": {
        "file": "g6_heuristic_ai.nut",
        "title": "P4 Heuristic AI: Family Scoring, Lich Bodyguard Priority, Walker Slay vs Mounted No-Slay & Anti-Loop",
    },
    "g7": {
        "file": "g7_ui_camp_and_art.nut",
        "title": "P3 UI & Art: Camp Mount Prep Transactions/Rollback, Skillbar Capacity, Charge Preview & Placeholders",
    },
    "g8": {
        "file": "g8_paired_benchmarks.nut",
        "title": "P5 Ground Benchmarks: Six Side-Swapped Matchups & Rule Snapshots",
        "timeout": 1500,  # about 13 minutes
    },
    "g9": {
        "file": "g9_every_unit_dies.nut",
        "title": "Units: every unit type and champion can be killed in every way",
        "timeout": 1500,  # Six death modes across the complete roster
    },
    "g10": {
        "file": "g10_difficulty_scaling.nut",
        "title": "Difficulty scaling, champion multiplier and beast champion cap",
    },
    "g11": {
        "file": "g11_flight_p1.nut",
        "title": "P1 Flight Engine: Stances, V4.0 Hover Fatigue, Layering, Crash Falls, 4-Quadrant Charge, Anti-Air, FlyOver/PassUnder, Raise/Holy & UI",
    },
    "g12": {
        "file": "g12_flight_p2_ai.nut",
        "title": "P2 Flight AI & Anti-Air: No-Wait, 2T Anti-Kite, Hover Safety, Pets/Coffins, Pass-Under, Mirror Battles & Non-flight1 Fallback",
    },
    "g13": {
        "file": "g13_flight_planb_live.nut",
        "title": "P2 Plan B Flight Live: 1:1 Client-Rust Legal Parity, Paired Same-Seed Benchmark & Non-Flight Regression",
        "timeout": 2400,
        "needs_plan_b_server": True,
    },
    "g14": {
        "file": "g14_flight_p3_p4.nut",
        "title": "P3+P4 Consolidated Flight Content: 27 Mounts, 12 Wing Bardings, 19 Entities, Skills, Materials/Taxidermy, Taming 95+, Arena 1-8, UI, 91 WAVs & 3600+ Brushes",
        "timeout": 1800,  # 44 complete alternating flight battles; stall detection remains independent.
    },
    "g15": {
        "file": "g15_flight_p5_events.nut",
        "title": "P5 All 43 World-Map Events, 43x 640x256 Banners, Banshee Orthogonality, VFX, 92 Lore, Mount Promo & Maxi Tooltips Scheme B",
        "timeout": 300,
    },
    "g16": {
        "file": "g16_campaign_care.nut",
        "title": "15-day real world-clock campaign: companion supplies, recovery and upkeep",
        "timeout": 420,
    },
    "g18": {
        "file": "g18_davkul_aftermath.nut",
        "title": "Davkul Rising: post-battle camp, contracts and town entry",
        "timeout": 300,
    },
    "g17": {
        "file": "g17_plan_a_undead.nut",
        "title": "Plan A: mounted undead, guards and coffin riders against three hostile formations",
        "timeout": 1200,
    },
}

# Long frontier campaigns are isolated from the shared tactical arena.
GROUPS.update({
    "g19": {"file": "g19_world_hubs_tribes.nut", "title": "Frontier generation, ownership and alliances", "timeout": 2400},
    "g20": {"file": "g20_crisis_orc_undead.nut", "title": "Frontier economy, crises, governance and captives", "timeout": 3600},
    "g21": {"file": "g21_combat_elem_bbf.nut", "title": "Post-armor damage, mammoths and real item lifecycle", "timeout": 1200},
})

GROUP_ALIASES = {
    "g1": ["g1a", "g1b"],
    # Standard includes the flight mechanics and event regression groups. Release
    # adds the flight AI and the content mirror battles. Long audits stay explicit.
    "standard": ["g1a", "g1b", "g2", "g3", "g4", "g5", "g6", "g7", "g10", "g11", "g15"],
    "release": [g for g in GROUPS if g not in {"g8", "g9", "g13", "g16", "g17", "g18", "g19", "g20", "g21"}],
    "frontier": ["g19", "g20", "g21"],
    "p1": ["g1a", "g1b", "g2", "g3", "g4", "g5", "g6", "g7", "g10", "g11"],
    "p2": ["g1a", "g1b", "g2", "g3", "g4", "g5", "g6", "g7", "g10", "g11", "g12"],
    "p34": ["g1a", "g1b", "g2", "g3", "g4", "g5", "g6", "g7", "g10", "g11", "g12", "g14"],
    "mega1": ["g1a", "g1b", "g2", "g3", "g4", "g5", "g6", "g7", "g9", "g10", "g11", "g12", "g14"],
    "mega2": ["g5", "g7", "g9", "g14", "g15"],
}

# Strategy A single-launch plan ordering:
# - TACTICAL_BATCH_ORDER groups share one campaign and one flat tactical arena (with full inter-group arena reset).
# - WORLD_GROUP_ORDER groups each get a fresh campaign in the same process via world_state.exitGame() -> main_menu_state.
# - Run the final mirror arena last. Its loot/settlement screens need not transition to another campaign.
# - Isolate the exhaustive death sweep and long combat/server benchmarks after quicker checks.
TACTICAL_BATCH_ORDER = ["g1b", "g1a", "g3", "g6"]
WORLD_GROUP_ORDER = ["g2", "g4", "g5", "g7", "g10", "g11", "g12", "g15", "g16", "g18", "g14"]
STANDALONE_GROUPS = ("g19", "g20", "g21", "g9", "g8", "g17", "g13")
GROUP_SEEDS = {
    "g1a": "CAVTESTG1A",
    "g1b": "CAVTESTG1B",
    "g2": "CAVTESTG2",
    "g3": "CAVTESTG3",
    "g4": "CAVTESTG4",
    "g5": "CAVTESTG5",
    "g6": "CAVTESTG6",
    "g7": "CAVTESTG7",
    "g9": "CAVTESTG9",
    "g10": "CAVTESTG10",
    "g11": "CAVTESTG11",
    "g12": "CAVTESTG12",
    "g14": "CAVTESTG14",
    "g15": "CAVTESTG15",
    "g18": "CAVTESTG11",
    "g16": "CAVTESTG15",  # Use the same world as the event group.
}

# Exact 1..63 coverage matrix mapping every Section 12 verification item to its group, file, and test function.
TEST_MATRIX: list[tuple[int, str, str, str]] = [
    (1, "g1a", "test_01_charge_ram_cooldown", "冲撞2/3/4格固定值与阶值、狼流血、3回合冷却(开战就绪/未中与打回计/击杀不重置)"),
    (2, "g2", "test_02_all_34_mounts_durability_and_derived", "34种坐骑基础耐久(狼鬣蛛+5后值)及铁蹄/棺椁/起尸/凝聚派生值、14鞍甲与分流回流"),
    (3, "g1a", "test_03_dismount_triggers", "坠马(耐久归零、<50%被钩/击退、NoDaze/KeepAP、仅钩落留耐久)"),
    (4, "g1a", "test_04_spearwall_zoc_wheel", "矛墙打回(战猪/地狱犬例外)、控制区路径、铁蹄穿1格、回马无借机与冲锋互斥"),
    (5, "g1a", "test_05_charge_lock_no_root", "冲锋锁拦截换位/回避步法/暗夜飞行及友军换位，不置IsRooted且不减半触及"),
    (6, "g1a", "test_06_staff_tax_and_nonweapon_reach", "导师法杖豁免AP税、非武器攻击不带坐骑触及"),
    (7, "g5", "test_07_enemy_spawn_rates_and_day_gates", "敌方骑兵刷新比例(普通<=25%/冠军<=40%单兵上限)、冠军升阶、第50/100天门槛与读档不重掷"),
    (8, "g2", "test_08_loot_drop_rates_and_ranges", "掉落概率与耐久区间批量统计(活60%/30-70%、亡100%残骸20%、冠军100%、毁损鞍甲50%)"),
    (9, "g1a", "test_09_save_roundtrip_records", "存档/序列化往返(绑定、残骸、未知模块保留、旧档无坐骑、物品内存流零漂移)"),
    (10, "g6", "test_10_ai_charge_scoring_and_safety", "启发式AI选敌、冲锋、追击、避险放弃、步兵斩马与骑兵禁斩马、防重复失败死循环"),
    (11, "g1a", "test_11_weight_impact_and_juggernaut", "铁蹄重量冲击W(仅头+身甲)、50%、种类上限与钢铁重压取高、过顶击/反骑分离"),
    (12, "g1a", "test_12_paladin_pull_dismount", "圣骑士系(钢铁重压位移免疫)耐久<50%仍能被钩下马"),
    (13, "g5", "test_13_grandmaster_hq_unicorn", "大团长固定骑独角兽(85->97耐久)与普通坠马、结界不误崩、总部首通保底唯一1匹独角兽"),
    (14, "g5", "test_14_charge_lethality_distribution", "普通精英/冠军/大团长满距冲锋+践踏对满甲3阶亡灵实投伤害分布与直杀率统计"),
    (15, "g2", "test_15_horsemanship_perk_rolls", "骑术特技组初次全概率、升阶半概率、两骑士必出、教学保留、旧档补一次、其他起源正常"),
    (16, "g1a", "test_16_zombie_ghost_riding", "行尸/普通幽魂骑乘(幽魂失穿行坠马恢复、承伤减半、<50%可钩落)"),
    (17, "g2", "test_17_spectral_knight_full", "缚灵骑士五项+-5/远防999/9AP/四选一/赠马/双模式共用冷却/贯阵60度穿两敌/第3回合30%凝聚一次"),
    (18, "g1a", "test_18_armor_split_boundary", "身甲磨损分担上限35%、鞍甲按穿甲挡伤、完全穿甲物理vs魂伤、无身甲/溢出/归零/档位代价"),
    (19, "g1a", "test_19_light_heavy_refund", "轻重判定(马驼鞍甲+甲重30/31、战中换武器不变、狼鬣犬蛛恒轻)与前2格各返1AP/分段上限2"),
    (20, "g1b", "test_20_brace_intercept_ambush", "步兵拒马(x1.35)、迎刺(地狱犬仍吃、战猪吃墙不退)、长柄截杀+10、骑兵持矛对骑例外"),
    (21, "g1a", "test_21_mounted_archery", "骑射分弓/投掷/轻重弩/火枪/蛛魔、净移2格驰射、折返不触发、重弩火枪移动禁装填"),
    (22, "g3", "test_22_capture_undead_cavalry", "收服亡灵骑兵三条路径、骑乘/坠马正确形态且无战利品、收放不回血、50%恢复骑乘、x60%耐久往返"),
    (23, "g2", "test_23_bone_binding_four_paths", "16种活坐骑x四条缚骨途径、材料/虚弱时长与互斥/耐久/鞍甲退回/活人解绑/魂炉撤回/收殓3天过期"),
    (24, "g5", "test_24_enemy_horsemanship_perks", "敌方骑术特技逐单位普通/冠军数量与项目、甲重30/31、近远程、蛛魔跳过践踏、步行不带"),
    (25, "g4", "test_25_pet_saddle_roundtrip", "宠物上鞍/解鞍14行映射、等级/特质/永久伤/外观/精确伤势与差价保留、满上限禁解鞍、旧档兼容"),
    (26, "g1b", "test_26_anti_cavalry_matrix", "矛/长柄/双标签/两格双手x步骑x步兵/新骑/宠物/原版狼骑及分离体反骑倍率与+5命中矩阵"),
    (27, "g1b", "test_27_long_weapon_close_exempt_and_reach", "长柄与两格近战贴身免罚、持矛骑兵5/7触及切换、陷阵/惊马/战驼高鞍"),
    (28, "g1b", "test_28_slay_mount_full", "斩马资格随步战/骑乘/坠马/散去刷新、骑乘禁斩马、挥砍费用/+5疲劳/贴身-15/必身体/骑手半伤/坐骑x2.0/鞍甲>=50%穿"),
    (29, "g1b", "test_29_pincer_and_hunt", "夹击60/120/180度、牵制者死亡、同轮去重；追猎取消移动减疲劳/首击溃逃+5命中"),
    (30, "g1b", "test_30_charge_path_turn_startle_block", "路径转向规则、骆驼2格惊马圈、撞停与巨兽/免疫处理、非破坏预览"),
    (31, "g4", "test_31_daily_embalm_and_bone_repair", "每日防腐30/35/40/45%叠加、盐窖免耗写标记、仅甲伤/同伤每日1尸骸、单入库暂停、活物35%不叠活宠"),
    (32, "g2", "test_32_settlement_unique_ledger", "战后唯一结算(胜败/撤退/昏迷/化雾/同击双亡/魅惑/起尸/解雇/满仓待领/收殓过期)UID单归属"),
    (33, "g5", "test_33_formations_garrison_and_intel", "7种编队、古堡事后晋升与调动不重掷、强度x1.3/经验x1.25各乘一次、大地图情报与单队分布"),
    (34, "g2", "test_34_castle_teaching_unicorn_nightmare", "古堡骑术传授(教官/等级/费用/离队与提前升阶退款)、独角兽圣角净化1友军、多梦魇噩梦仅续期"),
    (35, "g3", "test_35_single_entry_raise_and_rollback", "单入口复活死者(0新增按钮)、同击同格双亡连带45%临时骑、非原配/原版狼骑/祝圣/无头排除与失败回滚"),
    (36, "g4", "test_36_lich_king_mount_event", "冢王归鞍(两路线/新旧档/暂缓/自备马先装免费/10胜+2玉不变、仅扣所选一组战利品发30耐久旧骑)"),
    (37, "g4", "test_37_coffin_mount_binding_and_rescale", "普通棺椁缚魂配骑(主宠/候补/仓库、1锁链+3阶1魂玉各扣一次、禁嵌套、35/50<->21/30 rescale零漂移)"),
    (38, "g4", "test_38_twin_chain_and_coffin_loss", "双生魂链借魂不借马、候补替战带自身坐骑、收放不重置冷却、失棺自备甲返还一次"),
    (39, "g7", "test_39_skillbar_buttons_and_zero_extra", "满技能导师与普通亡灵法师步行/骑乘/放宠/替战按钮统计：复活与棺椁净增0按钮、无getItem崩溃"),
    (40, "g6", "test_40_lich_bodyguard_and_family_ai", "尸妖王护卫优先级(导师受威胁解围vs安全侧击)、7 个种类的 AI偏好、战猪撞停、蛛魔吐网、临时骑首轮禁冲"),
    (41, "g7", "test_41_camp_panel_transactions", "坐骑整备面板(名册/棺椁/仓库三页签、每页9项、步战/卸马/移甲/同名区分/取消回滚/原子应用防双击/待领)"),
    (42, "g4", "test_42_coffin_family_expansion", "人形宠物两阶骆驼与地狱犬、四类地精骑地狱犬、普通宠物禁3阶马狼、按档只收一次费"),
    (43, "g3", "test_43_soul_bind_command_tame_dedup", "原骑收服/亲手起尸后驱役(仅步棺)/他人起尸/锁魂复生满血待收编/标记自起/召唤排除与防临时骑入库"),
    (44, "g2", "test_44_oath_route_boundaries", "勇士/天灾/未立誓路线边界：仅勇士升墓冢与缚灵骑士，天灾锁魂者与两路尸妖王独立"),
    (45, "g1a", "test_45_light_mount_weight_limit", "轻型载重甲重29/30/31边界、四入口一致、健壮不降甲重、异常正值按0、超限步行"),
    (46, "g5", "test_46_hyena_riders_and_excluded_enemies", "敌方鬣狗骑手(苦行僧/刀锋舞者/冠军50%狂暴/副手+1AP)、地精督军与亡灵法师始终步行、超重敌不掉马"),
    (47, "g4", "test_47_lich_five_treasure_groups", "冢王归鞍5组随葬品逐组核账(足量/少1/多组/收藏/满仓/取消/重开防复领)、银碗与银器绝不混扣"),
    (48, "g4", "test_48_all_64_pet_prototypes", "72个宠物短名白名单全覆盖(43骑手+9上鞍+20禁配，含8种rr_skeleton_*)、绿皮兼容不扩主宠、普通vs冠军木乃伊、甲重30/31"),
    (49, "g1b", "test_49_spear_mastery_and_dual_wield", "矛精通与斩马隔离(剑杖先叉刺/先斩马均不享不耗免费矛击)、双持副手+1AP税且骑战不免"),
    (50, "g2", "test_50_ten_thousandth_perk_rolls", "骑术特技组万分制(750/10000、1250/10000)防退化为7%/12%、禁止同角色重复抽"),
    (51, "g2", "test_51_item_ownership_and_eimo_safety", "已绑定/收藏/待售/上鞍/待领/魂炉预付/镜像/带甲物品EIMO默认不待售与所有权唯一守恒"),
    (52, "g7", "test_52_placeholders_and_ui_data", "34坐骑14鞍甲图标/提示、缚灵骑士四选一数据、冲锋路径预览与PreferredLanding切换、敌骑威胁提示"),
    (53, "g2", "test_53_bbfusion_exclusion", "BBFusion排除全部14件鞍甲与坐骑(固定属性无随机词条、损伤读档不重置)，对照普通装备正常"),
    (54, "g2", "test_54_forge_desecrate_and_factory_armor", "冥铁重铠直造与祝圣马铠堕圣重铸(5+700 vs 报仇2+350、0玉0金、撤回退原伤原甲)、出厂甲FactoryGiven仅发一次"),
    (55, "g1a", "test_55_saddle_armor_thresholds", "鞍甲>50%完好/==50%破损/1点有效/0点失效(停特效但留重量代价与骨修资格)、修回1点恢复"),
    (56, "g1a", "test_56_split_exact_ledger", "Wear=80/H=40/S=14精确对账：0/30/50/70/100%穿甲、厚骨覆甲、M=1、拒马5/18与斩马14/28、三击14/14/20->17/0"),
    (57, "g1b", "test_57_ram_guaranteed_and_split_phases", "冲撞50次必中(高近防+盾墙)、冲撞致死跳过武器段、矛墙打回无冲撞、首击与反骑只乘武器段"),
    (58, "g1b", "test_58_post_ram_recheck", "冲撞后目标坠马(武器段按步兵重算取消反骑与分流、持矛恢复+2触及)或死亡(跳过不追打分离体)"),
    (59, "g1b", "test_59_brace_reduction_and_caps", "迎刺减伤(46->15、15->0、狼封顶15->7)、矛墙80/100->60/75与挡矛45/56.25、单次反应互斥"),
    (60, "g1b", "test_60_weapon_anti_cavalry_catalog", "战矛/战叉/长枪/剑杖/日安棒/火矛/钩镰/长斧/长棒/大斧全表反骑倍率与斩马资格校验"),
    (61, "g1b", "test_61_brace_adjacency_and_zero_cost", "迎刺贴身判定(另敌贴身禁迎刺不记次、2格威胁可迎刺、0AP/0疲劳、每轮一次、地狱犬仍吃)"),
    (62, "g1b", "test_62_spetum_three_strike_sequence", "剑杖叉刺/过顶/斩马换用(x1.25一次+坐骑x2.0不叠x1.35)、三连击余量按12.3精确对账"),
    (63, "g1b", "test_63_nets_and_spectral_immunity", "投网/拖网/吐网：实体骑兵禁冲回/触及x0.5/战猪不撞停、灵体与普通幽魂始终免疫、拖网不拖动、骑手投网6AP/拖网7AP/挣脱4AP"),
]

PAIR_SCENARIOS: list[tuple[str, str]] = [
    ("pair_01_6hcav_vs_6plate", "6重骑 vs 6板甲步兵 (AB/BA镜像交换)"),
    ("pair_02_6hcav_vs_6spearshield", "6重骑 vs 6矛盾步兵 (矛墙与拒马反制)"),
    ("pair_03_12inf_vs_8inf4cav", "12步兵 vs 8步4骑 (夹击与编队价值)"),
    ("pair_04_12cav_vs_8inf4cav", "12骑 vs 8步4骑 (纯骑 vs 混编对照)"),
    ("pair_05_horse_archers_vs_melee", "6骑射手 vs 6近战 (拉扯、驰射与装填)"),
    ("pair_06_oathbringer_exemplar_stress", "规则快照，重骑冲撞和双手武器行动点"),
    ("pair_07_spectral_and_light_stress", "规则快照，轻骑前两格返还"),
    ("pair_08_grandmaster_vs_barrow_knights", "大团长+独角兽 vs 满甲墓冢骑士 (分部位、单次最大伤与阵亡率)"),
    ("pair_09_sustained_10_battles_budget", "规则快照，四个日期的敌骑密度、尸骸养护和修复比例"),
]


def build_fast_ui_js() -> str:
    """Zero-animation UI helper + multi-resolution Flight HUD geometry probe for automated verification."""
    return r'''"use strict";
(function () {
    if (typeof Constants !== "undefined") Constants.SCREEN_FADE_IN_OUT_DELAY = 0;
    if (typeof LoadingScreen !== "undefined") {
        LoadingScreen.prototype.show = function (_data) {
            this.mFadeInOutDelay = 0;
            this.mIsVisible = true;
            if (this.mContainer !== null) this.mContainer.removeClass("display-none").addClass("display-block").css({ opacity: 1 });
            var self = this;
            setTimeout(function () { self.notifyBackendScreenAnimating(); self.notifyBackendScreenShown(); }, 0);
        };
        LoadingScreen.prototype.hide = function () {
            this.mFadeInOutDelay = 0;
            this.mIsVisible = false;
            if (this.mContainer !== null) this.mContainer.removeClass("display-block").addClass("display-none").css({ opacity: 0 });
            var self = this;
            setTimeout(function () { self.notifyBackendScreenAnimating(); self.notifyBackendScreenHidden(); }, 0);
        };
    }
    function installCavTestProbes() {
        if (typeof TacticalScreen === "undefined" || !TacticalScreen.prototype) {
            setTimeout(installCavTestProbes, 50);
            return;
        }
        if (typeof $ !== "undefined" && $.fn && $.fn.data && !$.fn.data._cavPlaceholderSafe) {
            var origJqData = $.fn.data;
            var safeJqData = function (key) {
                var res = origJqData.apply(this, arguments);
                if (arguments.length === 1 && key === "placeholder" && (res === undefined || res === null)
                    && this && this.length && this.hasClass && this.hasClass("entity-image")) {
                    return $("<img/>");
                }
                return res;
            };
            safeJqData._cavPlaceholderSafe = true;
            $.fn.data = safeJqData;
        }
        if (typeof TacticalScreenTurnSequenceBarModule !== "undefined"
            && TacticalScreenTurnSequenceBarModule.prototype
            && !TacticalScreenTurnSequenceBarModule.prototype._cavTestClearPatched) {
            TacticalScreenTurnSequenceBarModule.prototype._cavTestClearPatched = true;
            var origTsbClear = TacticalScreenTurnSequenceBarModule.prototype.clear;
            TacticalScreenTurnSequenceBarModule.prototype.clear = function () {
                if (this.mEntitySliderContainer) {
                    try {
                        this.mEntitySliderContainer.find("*").velocity("stop", true);
                        this.mEntitySliderContainer.velocity("stop", true);
                    } catch (eV) {}
                }
                return origTsbClear.apply(this, arguments);
            };
        }
        TacticalScreen.prototype.cavTestProbeFlightHud = function (_payload) {
            var report = { ok: false, resolutions: [], badImages: 0, checkedImages: 0, error: "" };
            var htmlEl = document.documentElement;
            var bodyEl = document.body;
            var rootEl = this.mContainer ? this.mContainer[0] : null;
            var origHtmlFs = htmlEl ? htmlEl.style.fontSize : "";
            var origBodyW = bodyEl ? bodyEl.style.width : "";
            var origBodyH = bodyEl ? bodyEl.style.height : "";
            var origRootW = rootEl ? rootEl.style.width : "";
            var origRootH = rootEl ? rootEl.style.height : "";
            var tsb = this.mTurnSequenceBarModule || null;
            var restoredHidden = [];
            var ensureAncestorsShown = function (startEl) {
                var cur = startEl;
                while (cur && cur !== document.body && cur !== document.documentElement) {
                    var cs = window.getComputedStyle ? window.getComputedStyle(cur) : null;
                    if (cs && cs.display === "none") {
                        var hadCls = $(cur).hasClass("display-none");
                        restoredHidden.push({ el: cur, prevInline: cur.style.display, hadClass: hadCls });
                        if (hadCls) $(cur).removeClass("display-none");
                        cur.style.display = "block";
                    }
                    cur = cur.parentNode;
                }
            };
            try {
                if (!tsb || typeof tsb.paleQueryFlightHudGeometry !== "function") {
                    report.error = "missing TurnSequenceBarModule.paleQueryFlightHudGeometry";
                } else {
                    if (_payload && _payload.statsData && typeof tsb.updateStatsPanel === "function") {
                        tsb.updateStatsPanel(_payload.statsData);
                    }
                    if (typeof tsb.showStatsPanel === "function") {
                        tsb.showStatsPanel(true, true);
                    }
                    if (tsb.mStatsContainer && tsb.mStatsContainer[0]) {
                        ensureAncestorsShown(tsb.mStatsContainer[0]);
                    }
                    if (_payload && _payload.chargePreview && typeof this.paleChargePreview === "function") {
                        this.paleChargePreview(_payload.chargePreview);
                    }
                    var specs = [
                        { label: "1280x720", w: 1280, h: 720, fs: "11px" },
                        { label: "1920x1080", w: 1920, h: 1080, fs: "16px" },
                        { label: "2560x1440", w: 2560, h: 1440, fs: "21px" }
                    ];
                    var allResOk = true;
                    for (var i = 0; i < specs.length; ++i) {
                        var sp = specs[i];
                        if (htmlEl) htmlEl.style.fontSize = sp.fs;
                        if (bodyEl) { bodyEl.style.width = sp.w + "px"; bodyEl.style.height = sp.h + "px"; }
                        if (rootEl) { rootEl.style.width = sp.w + "px"; rootEl.style.height = sp.h + "px"; }
                        if (rootEl) void rootEl.offsetWidth;
                        var g = tsb.paleQueryFlightHudGeometry();
                        var hudOverlapSkills = false;
                        if (this.mPaleChargeHud && this.mPaleChargeHud[0] && g.skillsRect) {
                            var cRect = this.mPaleChargeHud[0].getBoundingClientRect();
                            if (cRect.width > 0 && cRect.height > 0 && g.skillsRect.right > 0) {
                                var hh = cRect.right > g.skillsRect.left + 1.5 && cRect.left < g.skillsRect.right - 1.5;
                                var vh = cRect.bottom > g.skillsRect.top + 1.5 && cRect.top < g.skillsRect.bottom - 1.5;
                                hudOverlapSkills = hh && vh;
                            }
                        }
                        var item = {
                            label: sp.label,
                            visible: !!g.visible,
                            overlapStatus: !!g.overlapStatus,
                            overlapMountBar: !!g.overlapMountBar,
                            overlapSkills: !!g.overlapSkills,
                            hudOverlapSkills: hudOverlapSkills,
                            flightH: g.flightRect ? Math.round(g.flightRect.height) : 0,
                            mountH: g.mountRect ? Math.round(g.mountRect.height) : 0
                        };
                        if (!item.visible || item.overlapStatus || item.overlapMountBar || item.overlapSkills || item.hudOverlapSkills) {
                            allResOk = false;
                        }
                        report.resolutions.push(item);
                    }
                    var imgs = $(".pale-flight-bar img, .pale-mount-bar img, .pale-charge-hud img");
                    report.checkedImages = imgs.length;
                    for (var k = 0; k < imgs.length; ++k) {
                        var src = imgs[k].getAttribute("src") || "";
                        if (!src || src === "coui://gfx/" || src.slice(-1) === "/") {
                            report.badImages += 1;
                        }
                    }
                    if (typeof this.paleChargePreviewHide === "function") {
                        this.paleChargePreviewHide();
                    }
                    if (!allResOk && !report.error && tsb.mPaleFlightBar && tsb.mPaleFlightBar.row[0]) {
                        var fNode = tsb.mPaleFlightBar.row[0];
                        var lNode = tsb.mStatsContainer ? tsb.mStatsContainer.parent()[0] : null;
                        report.error = "fDisp=" + (window.getComputedStyle ? window.getComputedStyle(fNode).display : "?")
                            + " leftCls=" + (lNode ? lNode.className : "none");
                    }
                    report.ok = allResOk && report.badImages === 0 && report.resolutions.length === 3;
                }
            } catch (err) {
                report.error = String(err);
                report.ok = false;
            } finally {
                for (var hIdx = restoredHidden.length - 1; hIdx >= 0; --hIdx) {
                    var itemRest = restoredHidden[hIdx];
                    itemRest.el.style.display = itemRest.prevInline;
                    if (itemRest.hadClass) $(itemRest.el).addClass("display-none");
                }
                if (htmlEl) htmlEl.style.fontSize = origHtmlFs;
                if (bodyEl) { bodyEl.style.width = origBodyW; bodyEl.style.height = origBodyH; }
                if (rootEl) { rootEl.style.width = origRootW; rootEl.style.height = origRootH; }
            }
            if (this.mSQHandle !== null && typeof SQ !== "undefined") {
                SQ.call(this.mSQHandle, "onCavTestFlightHudResult", report);
            }
        };
        TacticalScreen.prototype.cavTestProbePlanBHud = function (_payload) {
            var el = document.getElementById("bgp-noble-hud");
            var html = el ? String(el.innerHTML || "") : "";
            var vis = !!(el && el.style.display !== "none");
            var report = {
                visible: vis,
                hasFallbackText: html.indexOf("有单位在空中，暂用基础自动战斗") >= 0
            };
            if (this.mSQHandle !== null && typeof SQ !== "undefined") {
                SQ.call(this.mSQHandle, "onCavTestPlanBHudResult", report);
            }
        };
        TacticalScreen.prototype.cavTestProbePlanBParity = function (_rawPayload) {
            var self = this;
            var deliver = function (rep) {
                try { console.log("[CAV_TEST_JS] parity_deliver ok=" + String(rep && rep.ok) + " err=" + String((rep && rep.error) || "")); } catch (eL) {}
                var h = (self && self.mSQHandle !== null && self.mSQHandle !== undefined)
                    ? self.mSQHandle
                    : ((typeof Screens !== "undefined" && Screens.TacticalScreen) ? Screens.TacticalScreen.mSQHandle : null);
                if (h !== null && h !== undefined && typeof SQ !== "undefined") {
                    SQ.call(h, "onCavTestPlanBParityResult", rep);
                }
            };
            try {
                var _payload = (typeof _rawPayload === "string") ? JSON.parse(_rawPayload) : (_rawPayload || {});
                var actorId = Number(_payload && _payload.actorId !== undefined ? _payload.actorId : -1);
                var liveLegal = (_payload && _payload.liveLegal && typeof _payload.liveLegal.length === "number") ? _payload.liveLegal : [];
                var parsed = (_payload && _payload.req && typeof _payload.req === "object")
                    ? _payload.req
                    : JSON.parse(String((_payload && _payload.jsonStr) || "{}"));
                parsed.debug_4table = true;
                if (_payload && _payload.fixedSimCheck) {
                    parsed.budget_ms = 300;
                    parsed.critical_budget_ms = 300;
                    parsed.rng_seed = 777121;
                }
                var hXhr = new XMLHttpRequest();
                hXhr.open("GET", "http://127.0.0.1:18765/health", true);
                hXhr.timeout = 1200;
                hXhr.onload = function () {
                    var hasFl1 = false;
                    var wideB = true;
                    try {
                        var hd = JSON.parse(hXhr.responseText || "{}");
                        wideB = !!hd.wide_budget;
                        if (hd.caps && hd.caps.length) {
                            for (var ci = 0; ci < hd.caps.length; ++ci) {
                                if (hd.caps[ci] === "flight1") hasFl1 = true;
                            }
                        }
                    } catch (eH) {}
                    var dXhr = new XMLHttpRequest();
                    dXhr.open("POST", "http://127.0.0.1:18765/plan_b_decide", true);
                    dXhr.setRequestHeader("Content-Type", "text/plain;charset=UTF-8");
                    dXhr.timeout = 4000;
                    dXhr.onload = function () {
                        try {
                            var resp = JSON.parse(dXhr.responseText || "{}");
                            if (!resp || !resp.ok) {
                                deliver({ ok: false, error: String((resp && resp.error) || ("http_" + dXhr.status)) });
                                return;
                            }
                            var rustPre = resp.rust_pre_prune || [];
                            var skipPureMove = {
                                "base": true, "hold_pass": true, "qh_swap": true, "step_and_attack": true,
                                "move_cover": true, "move_flank": true, "move_engage": true, "move_retreat": true,
                                "move_screen": true, "move_anti_charge": true, "move_occupy_corpse": true
                            };
                            var isTileKeyed = function (sid) {
                                return sid === "actives.pale_pass_under"
                                    || sid === "actives.rotation"
                                    || sid === "actives.footwork"
                                    || sid === "actives.rf_passing_step"
                                    || sid === "actives.rf_gain_ground"
                                    || sid === "actives.rf_move_under_cover"
                                    || sid.indexOf("bomb") >= 0
                                    || sid.indexOf("flask") >= 0
                                    || sid.indexOf("holy_water") >= 0;
                            };
                            var makeParityKey = function (sid, tid, tx, ty) {
                                if (sid === "__wait__") return "__wait__|self";
                                if (isTileKeyed(sid)) return sid + "|@" + tx + "," + ty;
                                if (tid < 0 || tid === actorId) return sid + "|self";
                                return sid + "|t" + tid;
                            };
                            var isFlightGoverned = function (sid) {
                                return sid === "actives.pale_pass_under"
                                    || sid === "actives.throw_net"
                                    || sid === "bag:throw_net"
                                    || sid === "actives.disarm"
                                    || sid === "bag:disarm"
                                    || sid === "actives.slash"
                                    || sid === "actives.thrust"
                                    || sid === "actives.impale"
                                    || sid === "actives.quick_shot"
                                    || sid === "actives.aimed_shot"
                                    || sid === "actives.shoot_bolt";
                            };
                            var liveSet = {};
                            var liveFlightSet = {};
                            for (var li = 0; li < liveLegal.length; ++li) {
                                var la = liveLegal[li];
                                if (!la || !la.skill_id || la.skill_id === "__end_turn__") continue;
                                var lsid = String(la.skill_id);
                                var ltid = Number(la.target_id);
                                var lkey = makeParityKey(lsid, ltid, Number(la.tile_x), Number(la.tile_y));
                                liveSet[lkey] = true;
                                if (isFlightGoverned(lsid)) liveFlightSet[lkey] = true;
                            }
                            var rustSet = {};
                            var extraInRust = [];
                            var rustPassUnderCount = 0;
                            var hasExpectedPassTile = false;
                            var rustNetTargetsNormal = false;
                            var rustNetTargetsGiant = false;
                            var rustBagNetTargetsNormal = false;
                            var rustBagNetTargetsGiant = false;
                            var rustBagDisarmTargetsAir = false;
                            var rustMeleeTargetsAir = 0;
                            var rustRangedTargetsAir = false;
                            var rustRangedTargetsGround = false;
                            var normAirId = Number(_payload.normalAirId !== undefined ? _payload.normalAirId : -99);
                            var giantAirId = Number(_payload.giantAirId !== undefined ? _payload.giantAirId : -99);
                            var groundId = Number(_payload.groundId !== undefined ? _payload.groundId : -99);
                            var normAirX = Number(_payload.normalAirX !== undefined ? _payload.normalAirX : -99);
                            var normAirY = Number(_payload.normalAirY !== undefined ? _payload.normalAirY : -99);
                            var giantAirX = Number(_payload.giantAirX !== undefined ? _payload.giantAirX : -99);
                            var giantAirY = Number(_payload.giantAirY !== undefined ? _payload.giantAirY : -99);
                            var expPX = Number(_payload.expectedPassX !== undefined ? _payload.expectedPassX : -99);
                            var expPY = Number(_payload.expectedPassY !== undefined ? _payload.expectedPassY : -99);

                            for (var ri = 0; ri < rustPre.length; ++ri) {
                                var rc = rustPre[ri];
                                if (!rc) continue;
                                var ract = String(rc.action || "");
                                if (skipPureMove[ract]) continue;
                                var rsid = (ract === "wait") ? "__wait__" : String(rc.skill_id || "");
                                if (!rsid) continue;
                                var rtid = Number(rc.target_id !== undefined ? rc.target_id : -1);
                                var rx = Number(rc.tile_x !== undefined ? rc.tile_x : -1);
                                var ry = Number(rc.tile_y !== undefined ? rc.tile_y : -1);
                                var rkey = makeParityKey(rsid, rtid, rx, ry);
                                rustSet[rkey] = true;
                                if (!liveSet[rkey]) extraInRust.push(rkey);

                                if (rsid === "actives.pale_pass_under") {
                                    rustPassUnderCount += 1;
                                    if (rx === expPX && ry === expPY) hasExpectedPassTile = true;
                                }
                                if (rsid === "actives.throw_net") {
                                    if (rtid === normAirId || (rx === normAirX && ry === normAirY)) rustNetTargetsNormal = true;
                                    if (rtid === giantAirId || (rx === giantAirX && ry === giantAirY)) rustNetTargetsGiant = true;
                                }
                                if (rsid === "bag:throw_net") {
                                    if (rtid === normAirId) rustBagNetTargetsNormal = true;
                                    if (rtid === giantAirId) rustBagNetTargetsGiant = true;
                                }
                                if ((rsid === "bag:disarm" || rsid === "actives.disarm") && (rtid === normAirId || rtid === giantAirId)) {
                                    rustBagDisarmTargetsAir = true;
                                }
                                if ((rsid === "actives.slash" || rsid === "actives.gash" || rsid === "actives.thrust" || rsid === "actives.impale")
                                    && (rtid === normAirId || rtid === giantAirId)) {
                                    rustMeleeTargetsAir += 1;
                                }
                                if (rsid === "actives.quick_shot" || rsid === "actives.aimed_shot" || rsid === "actives.shoot_bolt") {
                                    if (rtid === normAirId) rustRangedTargetsAir = true;
                                    if (rtid === groundId) rustRangedTargetsGround = true;
                                }
                            }
                            var missingFlight = [];
                            for (var fk in liveFlightSet) {
                                if (Object.prototype.hasOwnProperty.call(liveFlightSet, fk) && !rustSet[fk]) {
                                    missingFlight.push(fk);
                                }
                            }
                            deliver({
                                ok: true,
                                error: "",
                                hasFlight1Cap: hasFl1,
                                wideBudget: wideB,
                                extraInRustCount: extraInRust.length,
                                extraInRustSample: extraInRust.slice(0, 4).join(";"),
                                missingFlightInRustCount: missingFlight.length,
                                missingFlightSample: missingFlight.slice(0, 4).join(";"),
                                rustPassUnderCount: rustPassUnderCount,
                                hasExpectedPassTile: hasExpectedPassTile,
                                rustNetTargetsNormal: rustNetTargetsNormal,
                                rustNetTargetsGiant: rustNetTargetsGiant,
                                rustBagNetTargetsNormal: rustBagNetTargetsNormal,
                                rustBagNetTargetsGiant: rustBagNetTargetsGiant,
                                rustBagDisarmTargetsAir: rustBagDisarmTargetsAir,
                                rustMeleeTargetsAir: rustMeleeTargetsAir,
                                rustRangedTargetsAir: rustRangedTargetsAir,
                                rustRangedTargetsGround: rustRangedTargetsGround,
                                chosenSignature: String(resp.action_kind || "") + ":" + String(resp.skill_id || "") + ":" + Number(resp.target_ext_id || -1) + ":" + Number(resp.dest_x || -1) + "," + Number(resp.dest_y || -1),
                                elapsedMs: Number(resp.elapsed_ms || 0.0)
                            });
                        } catch (eParse) {
                            deliver({ ok: false, error: "parse:" + String(eParse) });
                        }
                    };
                    dXhr.onerror = function () { deliver({ ok: false, error: "decide_xhr_error" }); };
                    dXhr.ontimeout = function () { deliver({ ok: false, error: "decide_xhr_timeout" }); };
                    dXhr.send(JSON.stringify(parsed));
                };
                hXhr.onerror = function () { deliver({ ok: false, error: "health_xhr_error" }); };
                hXhr.ontimeout = function () { deliver({ ok: false, error: "health_xhr_timeout" }); };
                hXhr.send(null);
            } catch (eTop) {
                deliver({ ok: false, error: String(eTop) });
            }
        };
        TacticalScreen.prototype.cavTestProbeP34UI = function (_rawPayload) {
            var self = this;
            var deliver = function (rep) {
                var h = (self && self.mSQHandle !== null && self.mSQHandle !== undefined)
                    ? self.mSQHandle
                    : ((typeof Screens !== "undefined" && Screens.TacticalScreen) ? Screens.TacticalScreen.mSQHandle : null);
                if (h !== null && h !== undefined && typeof SQ !== "undefined") {
                    SQ.call(h, "onCavTestP34UIResult", rep);
                }
            };
            try {
                var payload = (typeof _rawPayload === "string") ? JSON.parse(_rawPayload) : (_rawPayload || {});
                var urls = (payload && payload.urls && typeof payload.urls.length === "number") ? payload.urls : [];
                var ext = (typeof WorldEventScreen !== "undefined" && WorldEventScreen.prototype) ? WorldEventScreen.prototype.PaleMountsExt : null;
                var rowNames = {};
                if (ext && ext.ROWS) {
                    for (var ri = 0; ri < ext.ROWS.length; ++ri) {
                        if (ext.ROWS[ri] && ext.ROWS[ri][0]) rowNames[String(ext.ROWS[ri][0])] = true;
                    }
                }
                var hasRows4 = !!(rowNames["滞空费"] && rowNames["开战能滞空"] && rowNames["起飞疲劳"] && rowNames["最远俯冲伤害"]);
                var hasMountFilter = false;
                if (ext && ext.FILTERS && ext.FILTERS.mount) {
                    for (var fi = 0; fi < ext.FILTERS.mount.length; ++fi) {
                        if (ext.FILTERS.mount[fi] && ext.FILTERS.mount[fi][0] === "flying" && ext.FILTERS.mount[fi][1] === "能飞的") {
                            hasMountFilter = true;
                        }
                    }
                }
                var hasArmorFilter = false;
                if (ext && ext.FILTERS && ext.FILTERS.armor) {
                    for (var ai = 0; ai < ext.FILTERS.armor.length; ++ai) {
                        if (ext.FILTERS.armor[ai] && ext.FILTERS.armor[ai][0] === "wing" && ext.FILTERS.armor[ai][1] === "翼鞍") {
                            hasArmorFilter = true;
                        }
                    }
                }
                var hasShowcaseFn = !!(typeof WorldEventScreen !== "undefined" && WorldEventScreen.prototype && typeof WorldEventScreen.prototype.mpFlightShowcase === "function");
                var stanceBtnsOk = false;
                if (hasShowcaseFn) {
                    var fakeCard = $('<div><div class="pale-m-head"><div class="pale-m-portrait"><img/></div></div></div>');
                    var fakeSnap = {
                        mountCatalog: { wyvern_tamed: { flying: true, hasFlightPreviewSheet: true, familyPreviewIndex: 3, familyPreviewCount: 5 } },
                        poses: { mount: { wyvern_tamed: [-3, 23, 1.0, 1.28] } }
                    };
                    var fakeRec = { mountID: "wyvern_tamed", family: "wyvern", name: "驯化双足飞龙", variant: 0, dur: 108, wreck: false, undead: false, icon: "ui/items/mounts/pale_mount_wyvern_tamed_70x70.png" };
                    var fakeState = { flightStance: "spread" };
                    WorldEventScreen.prototype.mpFlightShowcase.call({ drawPaleMountsCard: function () {} }, fakeCard, fakeSnap, fakeRec, null, true, "", false, "", null, "mount", fakeState);
                    var btns = fakeCard.find(".pale-fit-sbtn");
                    stanceBtnsOk = (btns.length === 3
                        && btns.eq(0).text() === "收翼"
                        && btns.eq(1).text() === "展翼" && btns.eq(1).hasClass("is-on")
                        && btns.eq(2).text() === "折翼");
                    fakeCard.remove();
                }
                var hudEl = document.getElementById("bgp-noble-hud");
                var hudHtml = hudEl ? String(hudEl.innerHTML || "") : "";
                var baseReport = {
                    ok: true,
                    error: "",
                    hasRows4: hasRows4,
                    hasMountFilter: hasMountFilter,
                    hasArmorFilter: hasArmorFilter,
                    hasShowcaseFn: hasShowcaseFn,
                    stanceBtnsOk: stanceBtnsOk,
                    hudHasGen92: hudHtml.indexOf("GEN 92") >= 0 || hudHtml.indexOf("Gen92") >= 0,
                    hudHasGen90: hudHtml.indexOf("GEN 90") >= 0 || hudHtml.indexOf("Gen90") >= 0,
                    totalUrls: urls.length,
                    loadedUrls: 0,
                    failedCount: 0,
                    failedSample: "",
                    minWidth: 999999
                };
                if (urls.length === 0) {
                    deliver(baseReport);
                    return;
                }
                var done = 0;
                var failed = [];
                var finished = false;
                var checkDone = function () {
                    if (finished || done < urls.length) return;
                    finished = true;
                    baseReport.failedCount = failed.length;
                    baseReport.failedSample = failed.slice(0, 5).join(";");
                    if (baseReport.minWidth === 999999) baseReport.minWidth = 0;
                    deliver(baseReport);
                };
                setTimeout(function () {
                    if (!finished) {
                        finished = true;
                        baseReport.failedCount = failed.length + (urls.length - done);
                        baseReport.failedSample = (failed.length ? failed.slice(0, 5).join(";") : "img_timeout");
                        if (baseReport.minWidth === 999999) baseReport.minWidth = 0;
                        deliver(baseReport);
                    }
                }, 4500);
                for (var ui = 0; ui < urls.length; ++ui) {
                    (function (u) {
                        var im = new Image();
                        im.onload = function () {
                            if (this.naturalWidth > 0 && this.naturalHeight > 0) {
                                baseReport.loadedUrls += 1;
                                if (this.naturalWidth < baseReport.minWidth) baseReport.minWidth = this.naturalWidth;
                            } else {
                                failed.push(u + ":0x0");
                            }
                            done += 1;
                            checkDone();
                        };
                        im.onerror = function () {
                            failed.push(u);
                            done += 1;
                            checkDone();
                        };
                        im.src = u;
                    }(String(urls[ui])));
                }
            } catch (eP34) {
                deliver({ ok: false, error: String(eP34) });
            }
        };
    }
    installCavTestProbes();
})();
'''


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def snapshot_protected_files() -> dict[str, str]:
    """Snapshot SHA-256 of all player savegames (excluding MSU StoredModUpdates) and config.cfg."""
    snap: dict[str, str] = {}
    if SAVE_DIR.exists():
        for p in sorted(SAVE_DIR.glob("*.sav")):
            if p.name in IGNORED_SAVE_NAMES:
                continue
            snap[f"savegames/{p.name}"] = sha256_file(p)
    if CONFIG_PATH.exists():
        snap["config.cfg"] = sha256_file(CONFIG_PATH)
    return snap


def verify_protected_files(before: dict[str, str]) -> list[str]:
    """Compare current savegames + config.cfg hashes against pre-run snapshot."""
    after = snapshot_protected_files()
    drifts: list[str] = []
    all_keys = sorted(set(before.keys()) | set(after.keys()))
    for k in all_keys:
        if before.get(k) != after.get(k):
            drifts.append(f"{k}: before={before.get(k, '<missing>')} after={after.get(k, '<missing>')}")
    return drifts


def read_settings_files() -> dict[pathlib.Path, bytes]:
    """The player's mod settings and config.cfg, kept in memory so a test that changes them can be undone."""
    files = [p for p in SAVE_DIR.glob("MSU#*.sav") if p.name not in IGNORED_SAVE_NAMES] + [CONFIG_PATH]
    return {p: p.read_bytes() for p in files if p.exists()}


def restore_settings_files(before: dict[pathlib.Path, bytes]) -> list[str]:
    restored = [p for p, content in before.items() if not p.exists() or p.read_bytes() != content]
    for p in restored:
        p.write_bytes(before[p])
    return [p.name for p in restored]


def move_to_recycle_bin(path: pathlib.Path) -> None:
    """Move a file to the Windows Recycle Bin (never hard-delete) via SHFileOperationW."""
    if not path.exists():
        return
    if os.name != "nt":
        raise RuntimeError(f"Recycle Bin move requires Windows; refusing hard delete of {path}")

    class SHFILEOPSTRUCTW(ctypes.Structure):
        _fields_ = [
            ("hwnd", wt.HWND),
            ("wFunc", wt.UINT),
            ("pFrom", wt.LPCWSTR),
            ("pTo", wt.LPCWSTR),
            ("fFlags", ctypes.c_ushort),
            ("fAnyOperationsAborted", wt.BOOL),
            ("hNameMappings", ctypes.c_void_p),
            ("lpszProgressTitle", wt.LPCWSTR),
        ]

    FO_DELETE = 0x0003
    FOF_SILENT = 0x0004
    FOF_NOCONFIRMATION = 0x0010
    FOF_ALLOWUNDO = 0x0040
    FOF_NOERRORUI = 0x0400

    op = SHFILEOPSTRUCTW()
    op.hwnd = None
    op.wFunc = FO_DELETE
    op.pFrom = str(path.resolve()) + "\0\0"
    op.pTo = None
    op.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI
    rc = ctypes.windll.shell32.SHFileOperationW(ctypes.byref(op))
    if rc != 0 or path.exists():
        # Fallback to Microsoft.VisualBasic RecycleBin via PowerShell if shell API returned non-zero.
        ps_cmd = (
            "Add-Type -AssemblyName Microsoft.VisualBasic; "
            f"[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile('{str(path.resolve())}', "
            "'OnlyErrorDialogs', 'SendToRecycleBin')"
        )
        subprocess.run(["powershell", "-NoProfile", "-Command", ps_cmd], check=True)
    if path.exists():
        raise RuntimeError(f"Failed to move temporary test package to Recycle Bin: {path}")


def get_game_pids() -> set[int]:
    table = subprocess.check_output(["tasklist", "/FO", "CSV", "/NH"])
    return {
        int(m)
        for m in re.findall(rb'^"(?:BattleBrothers|bb-launcher-gog)\.exe","(\d+)"', table, re.IGNORECASE | re.MULTILINE)
    }


def find_sfml_hwnd(pids: set[int]) -> int | None:
    """Return the first visible or minimized Battle Brothers SFML_Window HWND for pids, or None."""
    if not pids or os.name != "nt":
        return None
    user32 = ctypes.windll.user32
    found: list[int | None] = [None]
    WNDENUMPROC = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)

    def cb(hwnd, _lparam):
        pid = wt.DWORD(0)
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if pid.value not in pids:
            return True
        if not (user32.IsWindowVisible(hwnd) or user32.IsIconic(hwnd)):
            return True
        cls_buf = ctypes.create_unicode_buffer(128)
        user32.GetClassNameW(hwnd, cls_buf, 128)
        if cls_buf.value == "SFML_Window":
            found[0] = int(hwnd)
            return False
        title_buf = ctypes.create_unicode_buffer(256)
        user32.GetWindowTextW(hwnd, title_buf, 256)
        if title_buf.value.lower().startswith("battle brothers"):
            found[0] = int(hwnd)
            return False
        return True

    user32.EnumWindows(WNDENUMPROC(cb), 0)
    return found[0]


def has_sfml_window(pids: set[int]) -> bool:
    """Detect visible or minimized Battle Brothers SFML_Window via Win32 EnumWindows."""
    return find_sfml_hwnd(pids) is not None


def lower_sfml_window(pids: set[int]) -> bool:
    """Send Battle Brothers SFML_Window behind active windows without minimizing (keeps full frame loop)."""
    hwnd = find_sfml_hwnd(pids)
    if hwnd is None or os.name != "nt":
        return False
    HWND_BOTTOM = 1
    SWP_NOSIZE = 0x0001
    SWP_NOMOVE = 0x0002
    SWP_NOACTIVATE = 0x0010
    try:
        ctypes.windll.user32.SetWindowPos(
            wt.HWND(hwnd), wt.HWND(HWND_BOTTOM), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE
        )
        return True
    except Exception:
        return False


class TestGameJob:
    """A Windows job contains only the launcher we started and its children."""

    class ProcessList(ctypes.Structure):
        _fields_ = [("assigned", wt.DWORD), ("count", wt.DWORD), ("ids", ctypes.c_size_t * 128)]

    def __init__(self):
        self.kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        k = self.kernel
        k.CreateJobObjectW.argtypes = (wt.LPVOID, wt.LPCWSTR)
        k.CreateJobObjectW.restype = wt.HANDLE
        k.AssignProcessToJobObject.argtypes = (wt.HANDLE, wt.HANDLE)
        k.AssignProcessToJobObject.restype = wt.BOOL
        k.QueryInformationJobObject.argtypes = (wt.HANDLE, wt.DWORD, wt.LPVOID, wt.DWORD, wt.LPVOID)
        k.QueryInformationJobObject.restype = wt.BOOL
        k.TerminateJobObject.argtypes = (wt.HANDLE, wt.UINT)
        k.TerminateJobObject.restype = wt.BOOL
        k.CloseHandle.argtypes = (wt.HANDLE,)
        k.CloseHandle.restype = wt.BOOL
        self.job = k.CreateJobObjectW(None, None)
        if not self.job:
            raise ctypes.WinError(ctypes.get_last_error())
        self.proc = None

    def start(self, argv, cwd):
        self.proc = subprocess.Popen(argv, cwd=str(cwd), creationflags=subprocess.CREATE_NO_WINDOW)
        if not self.kernel.AssignProcessToJobObject(self.job, int(self.proc._handle)):
            error = ctypes.WinError(ctypes.get_last_error())
            self.proc.terminate()
            self.proc.wait(timeout=4)
            raise error

    def pids(self) -> set[int]:
        state = self.ProcessList()
        # JobObjectBasicProcessIdList = 3.
        if not self.kernel.QueryInformationJobObject(self.job, 3, ctypes.byref(state), ctypes.sizeof(state), None):
            raise ctypes.WinError(ctypes.get_last_error())
        return set(state.ids[:state.count])

    def close(self):
        if not self.job:
            return
        try:
            if not self.kernel.TerminateJobObject(self.job, 0):
                raise ctypes.WinError(ctypes.get_last_error())
            if self.proc is not None:
                self.proc.wait(timeout=5)
            deadline = time.monotonic() + 5
            while self.pids():
                if time.monotonic() >= deadline:
                    raise RuntimeError("The test game's child processes did not exit")
                time.sleep(0.05)
        finally:
            self.kernel.CloseHandle(self.job)
            self.job = None


def finish_game(job: TestGameJob, tmp_zip: pathlib.Path | None, saved_log: bytes | None) -> str:
    """Clean up the test bundle even when launching or stopping failed."""
    try:
        job.close()
        return LOG_PATH.read_text(encoding="utf-8", errors="replace") if LOG_PATH.exists() else ""
    finally:
        if tmp_zip is not None and tmp_zip.exists():
            move_to_recycle_bin(tmp_zip)
        # Another game started after our preflight. Its log and settings are live.
        if get_game_pids():
            raise RuntimeError("A separate game is active. Test stopped without changing its log or settings.")
        if saved_log is not None:
            LOG_PATH.write_bytes(saved_log)
        elif LOG_PATH.exists():
            move_to_recycle_bin(LOG_PATH)


def check_save_guard_in_source(path: pathlib.Path) -> tuple[bool, str]:
    """Static verification that a group test .nut explicitly nullifies world_state autosave & saveCampaign."""
    text = path.read_text(encoding="utf-8")
    has_hook = 'scripts/states/world_state' in text
    has_auto = re.search(r'q\.autosave\s*=\s*@?\s*\(\s*__original\s*\)\s*function\s*\(\s*\)\s*\{\s*\}', text) is not None
    has_save = re.search(r'q\.saveCampaign\s*=\s*@?\s*\(\s*__original\s*\)\s*function\s*\([^\)]*\)\s*\{\s*\}', text) is not None
    if has_hook and has_auto and has_save:
        return True, "ok"
    missing = []
    if not has_hook:
        missing.append("world_state hook")
    if not has_auto:
        missing.append("q.autosave no-op")
    if not has_save:
        missing.append("q.saveCampaign no-op")
    return False, "missing: " + ", ".join(missing)


def compile_nut(path: pathlib.Path) -> tuple[bool, str]:
    """Compile a single .nut file with sq.exe into a temporary file in TEMP and clean up immediately."""
    if not SQ_EXE.exists():
        return False, f"sq.exe not found at {SQ_EXE}"
    tmp_cnut = None
    try:
        fd, tmp_name = tempfile.mkstemp(prefix="cav_sq_", suffix=".cnut")
        os.close(fd)
        tmp_cnut = pathlib.Path(tmp_name)
        proc = subprocess.run(
            [str(SQ_EXE), "-c", "-o", str(tmp_cnut), str(path)],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=30,
        )
        if proc.returncode != 0:
            msg = (proc.stderr or proc.stdout or f"exit {proc.returncode}").strip()
            return False, msg
        return True, "ok"
    finally:
        if tmp_cnut is not None and tmp_cnut.exists():
            tmp_cnut.unlink(missing_ok=True)


def plan_campaigns(group_ids: list[str]) -> tuple[list[dict], list[str]]:
    """Arrange requested groups into Strategy A single-launch campaign plans + standalone stress groups."""
    seen: set[str] = set()
    ordered: list[str] = []
    for g in group_ids:
        if g not in seen:
            seen.add(g)
            ordered.append(g)
    standalone = [g for g in STANDALONE_GROUPS if g in seen]
    batch_set = {g for g in ordered if g not in STANDALONE_GROUPS}
    plans: list[dict] = []
    tac = [g for g in TACTICAL_BATCH_ORDER if g in batch_set]
    if tac:
        plans.append({"kind": "tactical", "groups": tac, "seed": GROUP_SEEDS.get(tac[0], "CAVTESTTAC")})
    for g in WORLD_GROUP_ORDER:
        if g in batch_set:
            plans.append({"kind": "world", "groups": [g], "seed": GROUP_SEEDS.get(g, "CAVTEST01")})
    # Any future unlisted batchable group defaults to an isolated world campaign.
    planned_set = {g for p in plans for g in p["groups"]}
    for g in ordered:
        if g not in STANDALONE_GROUPS and g not in planned_set:
            plans.append({"kind": "world", "groups": [g], "seed": GROUP_SEEDS.get(g, "CAVTEST01")})
    return plans, standalone


def build_suite_plan_nut(plans: list[dict]) -> str:
    """Generate the Squirrel preload script defining ::CavTestPlan and registering the unified suite runner."""
    plan_lines = []
    for p in plans:
        g_list = ", ".join(f'"{g}"' for g in p["groups"])
        plan_lines.append(
            f'        {{ Kind = "{p["kind"]}", Groups = [{g_list}], Scenario = "scenario.pale_sovereign", Seed = "{p["seed"]}", Affixes = false }}'
        )
    plans_body = ",\n".join(plan_lines)
    return (
        "// Auto-generated Strategy A multi-group test suite plan.\n"
        "::CavTestPlan <- {\n"
        "    Plans = [\n"
        f"{plans_body}\n"
        "    ]\n"
        "};\n\n"
        'local runnerMod = ::Hooks.register("z_tmp_cavalry_runner", "1.0.0", "Cavalry Test Suite Runner");\n'
        'if (!("CavTestFastUIRegistered" in ::getroottable())) { ::CavTestFastUIRegistered <- true; ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js"); }\n'
        'runnerMod.hook("scripts/states/world_state", function(q)\n'
        "{\n"
        "    q.autosave = @(__original) function() {};\n"
        "    q.saveCampaign = @(__original) function(...) {};\n"
        "});\n"
        'runnerMod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()\n'
        "{\n"
        '    ::include("cavalry_tests/common");\n'
        "    ::CavTest.installSuiteRunner(runnerMod, ::CavTestPlan);\n"
        "}, ::Hooks.QueueBucket.VeryLate);\n"
    )


def build_suite_zip_bytes(plans: list[dict]) -> bytes:
    """Build a single temporary diagnostic mod ZIP bundling all planned groups for one game launch."""
    common_path = TESTS_DIR / "common.nut"
    if not common_path.exists():
        raise FileNotFoundError(f"Missing shared harness: {common_path}")
    suite_groups = [g for p in plans for g in p["groups"]]
    if not suite_groups:
        raise ValueError("build_suite_zip_bytes requires at least one group")

    plan_nut = build_suite_plan_nut(plans)
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("cavalry_tests/common.nut", common_path.read_text(encoding="utf-8").encode("utf-8"))
        zf.writestr("scripts/!mods_preload/z_tmp_cavalry_00_plan.nut", plan_nut.encode("utf-8"))
        for gid in suite_groups:
            group_path = TESTS_DIR / GROUPS[gid]["file"]
            if not group_path.exists():
                raise FileNotFoundError(f"Missing test group script: {group_path}")
            ok_guard, reason_guard = check_save_guard_in_source(group_path)
            if not ok_guard:
                raise RuntimeError(f"Save-protection check failed for {group_path.name}: {reason_guard}")
            zf.writestr(
                f"scripts/!mods_preload/z_tmp_cavalry_test_{gid}.nut",
                group_path.read_text(encoding="utf-8").encode("utf-8"),
            )
        zf.writestr("ui/mods/z_tmp_cavalry_fast_ui.js", build_fast_ui_js().encode("utf-8"))
    data = buf.getvalue()
    with zipfile.ZipFile(io.BytesIO(data), "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            raise RuntimeError(f"Corrupt in-memory suite ZIP entry {bad}")
    return data


def build_group_zip_bytes(group_id: str) -> bytes:
    """Build the temporary diagnostic mod ZIP for a group strictly in memory."""
    spec = GROUPS[group_id]
    common_path = TESTS_DIR / "common.nut"
    group_path = TESTS_DIR / spec["file"]
    if not common_path.exists():
        raise FileNotFoundError(f"Missing shared harness: {common_path}")
    if not group_path.exists():
        raise FileNotFoundError(f"Missing test group script: {group_path}")

    ok_guard, reason_guard = check_save_guard_in_source(group_path)
    if not ok_guard:
        raise RuntimeError(f"Save-protection check failed for {group_path.name}: {reason_guard}")

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("cavalry_tests/common.nut", common_path.read_text(encoding="utf-8").encode("utf-8"))
        zf.writestr(
            f"scripts/!mods_preload/z_tmp_cavalry_test_{group_id}.nut",
            group_path.read_text(encoding="utf-8").encode("utf-8"),
        )
        zf.writestr("ui/mods/z_tmp_cavalry_fast_ui.js", build_fast_ui_js().encode("utf-8"))
    data = buf.getvalue()
    # Verify archive integrity immediately.
    with zipfile.ZipFile(io.BytesIO(data), "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            raise RuntimeError(f"Corrupt in-memory ZIP entry {bad} for group {group_id}")
    return data


def validate_matrix() -> list[str]:
    """Validate 1..63 completeness, uniqueness, and real function presence in group .nut files."""
    errors: list[str] = []
    nums = [num for num, _, _, _ in TEST_MATRIX]
    expected = list(range(1, 64))
    missing = sorted(set(expected) - set(nums))
    dups = sorted({n for n in nums if nums.count(n) > 1})
    if missing:
        errors.append(f"Missing Section 12 test numbers: {missing}")
    if dups:
        errors.append(f"Duplicate Section 12 test numbers: {dups}")

    file_cache: dict[str, str] = {}
    for num, gid, fn_name, _desc in TEST_MATRIX:
        if gid not in GROUPS:
            errors.append(f"#{num:02d}: unknown group {gid}")
            continue
        fname = GROUPS[gid]["file"]
        fpath = TESTS_DIR / fname
        if not fpath.exists():
            errors.append(f"#{num:02d}: missing group file {fname}")
            continue
        if fname not in file_cache:
            file_cache[fname] = fpath.read_text(encoding="utf-8")
        if f"function {fn_name}(" not in file_cache[fname]:
            errors.append(f"#{num:02d}: function '{fn_name}' not found in {fname}")
    return errors


def cmd_list() -> int:
    print("=== Pale Sovereign Cavalry Verification Matrix (Section 12: #01..#63) ===")
    print(f"{'#':>3s}  {'Grp':4s}  {'File':28s}  {'Function':42s}  Description")
    print("-" * 136)
    for num, gid, fn_name, desc in sorted(TEST_MATRIX, key=lambda x: x[0]):
        fname = GROUPS[gid]["file"]
        print(f"#{num:02d}  {gid:4s}  {fname:28s}  {fn_name:42s}  {desc}")
    print("\n=== G8: 6 mirrored battles (12 legs) and 3 rule snapshots ===")
    for sc_id, desc in PAIR_SCENARIOS:
        print(f"  {sc_id:38s}  {desc}")

    print("\n=== Live groups and expected case numbers (from the current scripts) ===")
    for gid, group in GROUPS.items():
        nums = sorted(expected_case_ids(gid))
        print(f"  {gid:4s} {group['file']:31s} {len(nums):2d} cases: " + ", ".join(map(str, nums)))
    print(f"  {len(GROUPS)} groups, {sum(len(expected_case_ids(g)) for g in GROUPS)} case results")
    errs = validate_matrix()
    print(f"\nMatrix audit: {len(TEST_MATRIX)}/63 items mapped, {len(PAIR_SCENARIOS)} benchmark rows, issues={len(errs)}")
    for e in errs:
        print(f"  [ISSUE] {e}", file=sys.stderr)
    return 0 if not errs else 1


def cmd_compile_check(dry_run: bool = False) -> int:
    mode_name = "DRY-RUN" if dry_run else "COMPILE-CHECK"
    print(f"=== Cavalry Test Suite {mode_name} ===")
    nut_files = sorted(TESTS_DIR.glob("*.nut"))
    if not nut_files:
        print("ERROR: no .nut files found in cavalry_tests/", file=sys.stderr)
        return 2

    failures = 0
    for nf in nut_files:
        ok_sq, msg_sq = compile_nut(nf)
        guard_note = "harness"
        ok_guard = True
        if nf.name != "common.nut":
            ok_guard, guard_note = check_save_guard_in_source(nf)
        status = "PASS" if (ok_sq and ok_guard) else "FAIL"
        print(f"  [{status}] {nf.name:30s} sq={msg_sq} save_guard={guard_note}")
        if not (ok_sq and ok_guard):
            failures += 1

    matrix_errs = validate_matrix()
    if matrix_errs:
        print(f"\nMatrix validation FAILED ({len(matrix_errs)} issues):")
        for e in matrix_errs:
            print(f"  [FAIL] {e}")
        failures += len(matrix_errs)
    else:
        print(f"\n  [PASS] Section 12 coverage matrix: 63/63 unique items verified in source.")

    if dry_run:
        print("\nValidating in-memory ZIP packaging (ZERO writes to data\\, ZERO game launches):")
        for gid in sorted(GROUPS.keys()):
            try:
                blob = build_group_zip_bytes(gid)
                with zipfile.ZipFile(io.BytesIO(blob), "r") as zf:
                    names = zf.namelist()
                print(f"  [PASS] z_tmp_cavalry_test_{gid}.zip (in-memory {len(blob)} bytes, entries={len(names)}: {', '.join(names)})")
            except Exception as exc:
                print(f"  [FAIL] group {gid}: {exc}")
                failures += 1

        # Validate Strategy A unified suite packaging and compile-check its generated 00_plan.nut.
        try:
            std_plans, _ = plan_campaigns(GROUP_ALIASES["standard"])
            plan_src = build_suite_plan_nut(std_plans)
            fd_p, tmp_p = tempfile.mkstemp(prefix="cav_plan_", suffix=".nut")
            os.close(fd_p)
            tmp_plan_path = pathlib.Path(tmp_p)
            try:
                tmp_plan_path.write_text(plan_src, encoding="utf-8")
                ok_p, msg_p = compile_nut(tmp_plan_path)
            finally:
                tmp_plan_path.unlink(missing_ok=True)
            if not ok_p:
                raise RuntimeError(f"generated 00_plan.nut compile error: {msg_p}")
            suite_blob = build_suite_zip_bytes(std_plans)
            with zipfile.ZipFile(io.BytesIO(suite_blob), "r") as zf:
                snames = zf.namelist()
            plan_desc = " -> ".join(f"{p['kind']}:{'+'.join(p['groups'])}" for p in std_plans)
            print(f"  [PASS] z_tmp_cavalry_test_suite.zip (in-memory {len(suite_blob)} bytes, entries={len(snames)}, plans={len(std_plans)}: {plan_desc})")
        except Exception as exc:
            print(f"  [FAIL] Strategy A suite package: {exc}")
            failures += 1

        # Verify data\ is untouched and clean.
        if DATA_DIR.exists():
            zips = sorted(p.name for p in DATA_DIR.glob("*.zip"))
            tmp_zips = [n for n in zips if n.lower().startswith(("z_tmp_", "zz_tmp_"))]
            print(f"\n  data\\ check: total_zips={len(zips)} (expected {EXPECTED_OFFICIAL_ZIP_COUNT}), tmp_zips={len(tmp_zips)}")
            if tmp_zips:
                print(f"  [FAIL] Unexpected temp ZIPs in data\\: {tmp_zips}")
                failures += 1

    print(f"\n{mode_name} result: {'ALL PASS' if failures == 0 else f'FAILED ({failures} issues)'}")
    return 0 if failures == 0 else 1


class LiveLogTail:
    """Read each appended byte once. Keep enough overlap for a split marker."""

    def __init__(self) -> None:
        self.offset = 0
        self.carry = b""
        self.errors = 0
        self.crashed = False

    def poll(self, path: pathlib.Path) -> str:
        try:
            size = path.stat().st_size
        except FileNotFoundError:
            return ""
        if size < self.offset:
            self.offset, self.carry = 0, b""
        if size == self.offset:
            return ""
        with path.open("rb") as stream:
            stream.seek(self.offset)
            block = stream.read()
        if not block:
            return ""
        self.offset += len(block)
        data = self.carry + block
        self.errors += data.count(b"Script Error") - self.carry.count(b"Script Error")
        if b"critical exception occur" in data.lower():
            self.crashed = True
        self.carry = data[-256:]
        return data.decode("utf-8", errors="replace")


def expected_case_ids(group_id: str) -> set[int]:
    """Derive the declared cases from the tested commit, including asynchronous groups."""
    source = (TESTS_DIR / GROUPS[group_id]["file"]).read_text(encoding="utf-8")
    return {int(n) for n in re.findall(r"^\s*(?:T\.(?:pass|caseRun|finishCase)|runJobs)\(\s*(\d+)\s*,", source, re.M)}


def plan_a_receipt_errors(rows: list[dict]) -> list[str]:
    """Require every undead formation and seed, including real pet actions and resource accounting."""
    expected = {(f"plan_a_{name}", 37000 + index * 100 + seed)
                for index, name in enumerate(("hunter", "lances", "flame")) for seed in (1, 2, 3)}
    try:
        if len(rows) != len(expected) or {(r["scenario"], int(r["seed"])) for r in rows} != expected:
            return ["missing, duplicate or unexpected Plan A battle"]
        for row in rows:
            values = {k: int(v) for k, v in row.items() if k != "scenario"}
            if any(n < 0 for n in values.values()):
                return ["negative Plan A result"]
            if values["pbCalls"] or values["stall"] or values["lateActions"] or not (1 <= values["rounds"] <= 6):
                return ["solver interference, watchdog stop or invalid Plan A round"]
            if values["rounds"] < 6 and values["allies"] and values["foes"]:
                return ["incomplete Plan A battle without an elimination"]
            if not (0 < values["decisions"] and 0 < values["actions"] and values["dealt"] + values["taken"] > 0
                    and values["petActions"] <= values["actions"]
                    and max(values["antiAir"], values["petNets"], values["freeNetMiss"]) <= values["net"]
                    and values["petNets"] <= values["petActions"]
                    and values["freeNetMiss"] <= values["antiAir"]
                    and values["net"] + values["charge"] + values["breath"] <= values["actions"]):
                return ["empty or inconsistent Plan A combat activity"]
            if not (values["rides"] <= min(3, values["allies"]) and max(values["allies"], values["foes"]) <= 5):
                return ["invalid survivor count for Plan A"]
            for field, maximum in (("hp", "hpMax"), ("mount", "mountMax"), ("foeHP", "foeMax"), ("foeMount", "foeMountMax")):
                if not 0 < values[maximum] or values[field] > values[maximum]:
                    return ["invalid Plan A health or mount durability"]
            if values["foeNetted"] > values["foeFalls"] or values["ourNetted"] > values["ourFalls"]:
                return ["inconsistent Plan A knockdown count"]
            if not (0 <= values["teamKey"] < 16777213 and 0 <= values["foeKey"] < 16777213):
                return ["missing Plan A starting lineups"]
            if any(bool(values[k]) != bool(values[n]) for k, n in (("hp", "allies"), ("foeHP", "foes"), ("mount", "rides"))):
                return ["inconsistent Plan A survivor health"]
        for formation in {k for k, _ in expected}:
            if not any(int(r["petActions"]) for r in rows if r["scenario"] == formation):
                return ["no coffin pet decisions in " + formation]
    except (KeyError, TypeError, ValueError):
        return ["malformed Plan A battle result"]
    return []


def plan_b_receipt_errors(rows: list[dict]) -> list[str]:
    """Verify actual paired battles, including use and isolation of the solver."""
    summary = [p for p in rows if p.get("scenario") == "p34_planb_pair_summary"]
    if len(summary) != 1:
        return ["missing or duplicate Plan B benchmark summary"]
    totals = summary[0]
    legs = [p for p in rows if "mode" in p]
    try:
        count = int(totals["pairs"])
        if count <= 0 or int(totals["legs"]) != 2 * count or len(legs) != 2 * count:
            return ["Plan A/B battle count does not match the summary"]
        seen = set()
        wins = {"PlanA": 0, "PlanB": 0}
        survivors = dict.fromkeys(wins, 0)
        for row in legs:
            mode = row["mode"]
            key = row["scenario"], int(row["seed"]), mode
            if key in seen or mode not in wins:
                return ["duplicate or invalid Plan A/B battle"]
            seen.add(key)
            calls, hits = int(row["pbCalls"]), int(row["pbHits"])
            if int(row["pbTimeouts"]) or int(row["rounds"]) <= 0:
                return ["timeout or empty Plan A/B battle"]
            if mode == "PlanA" and (calls or hits):
                return ["Plan A battle used the Plan B server"]
            if mode == "PlanB" and not (0 < hits <= calls):
                return ["Plan B did not return live decisions"]
            won, alive = int(row["won"]), int(row["aliveP"])
            if won not in (0, 1) or alive < 0:
                return ["invalid Plan A/B outcome"]
            wins[mode] += won
            survivors[mode] += alive
        if len({k[:2] for k in seen}) != count:
            return ["Plan A and B did not face the same formation and seed"]
        for mode, label in (("PlanA", "planA"), ("PlanB", "planB")):
            if int(totals[label + "Wins"]) != wins[mode] or int(totals[label + "Survivors"]) != survivors[mode]:
                return ["Plan A/B outcomes do not match the summary"]
        if any(int(totals[key]) != sum(int(row[key]) for row in legs) for key in ("pbCalls", "pbHits", "pbTimeouts")):
            return ["Plan B call counts do not match the individual battles"]
    except (TypeError, KeyError, ValueError):
        return ["incomplete Plan A/B battle receipt"]
    return []


def flight_balance_errors(pairs: list[dict]) -> list[str]:
    """Rebuild the three combat power ratios from independent per-leg HP receipts."""
    roles = ("fly_melee", "grd_melee", "fly_grounded", "ranged_fly_vs_ground")
    expected = {("p34_bal_" + role, seed, leg) for role in roles
                for seed in (range(34201, 34217) if role == roles[-1] else [34101, 34102]) for leg in ("AB", "BA")}
    totals = dict.fromkeys((*roles[:3], "fly_ranged", "grd_ranged"), 0.0)
    try:
        for row in pairs:
            if "leg" not in row:
                continue
            key = (row["scenario"], int(row["seed"]), row["leg"])
            if key not in expected:
                return ["duplicate or unexpected flight matchup"]
            expected.remove(key)
            if int(row["rounds"]) < 4 and min(int(row["aliveL"]), int(row["aliveR"])) > 0:
                return ["unfinished flight matchup"]
            left = float(row["hpL"]) / float(row["maxL"])
            right = float(row["hpR"]) / float(row["maxR"])
            if not (0 <= left <= 1 and 0 <= right <= 1):
                return ["invalid surviving HP fraction"]
            role = key[0].removeprefix("p34_bal_")
            diff = (left - right) if key[2] == "AB" else (right - left)
            if role == roles[-1]:
                totals["fly_ranged"] += 1.5 + diff
                totals["grd_ranged"] += 1.5 - diff
            else:
                totals[role] += 1.5 + diff
        if expected:
            return ["missing flight matchup"]
        for label, air, ground in [("melee", "fly_melee", "grd_melee"), ("ranged", "fly_ranged", "grd_ranged"),
                                   ("grounded", "fly_grounded", "grd_melee")]:
            ratio = totals[air] / totals[ground]
            summary = [r for r in pairs if r.get("scenario") == f"p34_bal_{label}_fly_vs_ground_ratio"]
            if len(summary) != 1 or not abs(ratio - float(summary[0]["ratio"])) <= 0.0006:
                return [f"inconsistent {label} flight combat power ratio"]
    except (TypeError, KeyError, ValueError, ZeroDivisionError):
        return ["incomplete flight battle receipt"]
    return []


def evidence_errors(group_id: str, cases: list[dict], pairs: list[dict], raw: str) -> list[str]:
    """A completion marker alone is not proof that a group's cases actually ran."""
    errors = []
    passed = sum(c["status"] == "PASS" for c in cases)
    seen = {c["num"] for c in cases}
    missing = expected_case_ids(group_id) - seen
    if missing:
        errors.append("missing cases: " + ", ".join(map(str, sorted(missing))))
    if not cases or len(seen) != len(cases):
        errors.append("empty or duplicate case output")
    totals = re.findall(
        rf"\[CAV_TEST\]\[GROUP_DONE\]\s+group={re.escape(group_id)}\s+pass=(\d+)\s+fail=(\d+)\s+total=(\d+)", raw
    )
    if len(totals) != 1 or tuple(map(int, totals[0])) != (passed, len(cases) - passed, len(cases)):
        errors.append("missing, duplicate or inconsistent group totals")
    if group_id == "g8" and not any(c["status"] == "FAIL" for c in cases):
        expected = re.search(r"\bcompleted=(\d+)", cases[0]["detail"]) if cases else None
        battles = [(p.get("scenario"), p.get("seed"), p["leg"]) for p in pairs if "leg" in p and "aliveA" in p]
        names = {n for n, _ in PAIR_SCENARIOS if n.startswith(("pair_01_", "pair_02_", "pair_03_",
                                                               "pair_04_", "pair_05_", "pair_08_"))}
        keys = {(name, seed) for name, seed, _ in battles if name and seed}
        if (not expected or len(battles) != int(expected[1]) or len(battles) != 2 * len(names)
                or len(keys) != len(names) or {k[0] for k in keys} != names
                or set(battles) != {(n, sd, side) for n, sd in keys for side in ("AB", "BA")}):
            errors.append("missing or mismatched ground mirror battles")
    elif group_id == "g9":
        for case in cases:
            if case["status"] != "PASS":
                continue
            counts = dict(re.findall(r"(checks|units|deaths)=(\d+)", case.get("detail", "")))
            if (int(counts.get("units", 0)) == 0 or int(counts.get("deaths", 0)) != 6
                    or int(counts.get("checks", 0)) != int(counts["units"]) * 6):
                errors.append(f"incomplete death coverage for #{case['num']}")
    elif group_id == "g17":
        errors.extend(plan_a_receipt_errors(pairs))
    elif group_id == "g13":
        errors.extend(plan_b_receipt_errors(pairs))
    elif group_id == "g14":
        errors.extend(flight_balance_errors(pairs))
    elif group_id == "g12":
        legs = [(p.get("scenario"), p.get("seed"), p["leg"]) for p in pairs if "leg" in p]
        expected = 6
        keys = {(scenario, seed) for scenario, seed, _ in legs if scenario and seed}
        if len(legs) != expected or len(keys) * 2 != expected or set(legs) != {
                (scenario, seed, side) for scenario, seed in keys for side in ("AB", "BA")}:
            errors.append("missing or mismatched mirror battles")
    return errors


def transient_watchdog(message: str) -> bool:
    """Only infrastructure stalls can benefit from an automatic isolated retry."""
    return message.startswith(("Timed out after ", "Log stalled with no growth for ", "SFML_Window closed before "))


def is_runtime_error(plain: str) -> bool:
    """Also surface caught cavalry exceptions, missing overlays and failed roster registration."""
    return (
        "Script Error" in plain
        or "critical exception" in plain.lower()
        or "Failed to load script file" in plain
        or "Unable to open file" in plain
        or "Unknown mime type" in plain
        or "SyntaxError:" in plain
        or "ReferenceError:" in plain
        or "TypeError:" in plain
        or ("Brush " in plain and "does not exist" in plain)
        or "Failed to load entity overlay brush" in plain
        # Named missing assets are warnings in this engine. World generation
        # also prints localized diagnostics for unnamed terrain transitions.
        or ("Unknown Brush requested:" in plain and re.search(
            r"Unknown Brush requested:\s*[A-Za-z_][\w.]*\s*$", plain, re.ASCII) is not None)
        or ("[亡灵主宰·骑兵]" in plain and "监听者出错" in plain)
        or ("[PaleSovereign.Flight] register" in plain and " failed (" in plain)
        or "[PaleSovereign.FX]" in plain
        or "[CAV_TEST] combat cleanup failure:" in plain
    )


def parse_log_results(raw_html: str) -> tuple[list[dict], list[dict], list[str], bool]:
    """Parse [CAV_TEST][PASS]/[FAIL], [CAV_PAIR], Script Errors, and GROUP_DONE from log.html."""
    rows = raw_html.split('<div class="row')
    cases: list[dict] = []
    pairs: list[dict] = []
    errors: list[str] = []
    group_done = False

    for row in rows[1:]:
        plain = " ".join(re.sub(r"<[^>]+>", " ", '<div class="row' + row).split())
        if is_runtime_error(plain):
            errors.append(plain[:320])
        if "[CAV_TEST][GROUP_DONE]" in plain:
            group_done = True
        m_case = re.search(r"\[CAV_TEST\]\[(PASS|FAIL)\] #(\d+)\s+([^\s|]+)(?:\s*\|\s*(.*))?$", plain)
        if m_case:
            cases.append({
                "status": m_case.group(1),
                "num": int(m_case.group(2)),
                "name": m_case.group(3),
                "detail": (m_case.group(4) or "").strip(),
            })
        if "[CAV_PAIR] " in plain:
            tail = plain.split("[CAV_PAIR] ", 1)[1]
            pairs.append(dict(re.findall(r"(\w+)=([^\s]+)", tail)))
    return cases, pairs, errors, group_done


def _parse_hhmmss(text: str) -> int | None:
    m = re.match(r"(\d{2}):(\d{2}):(\d{2})\b", text)
    if not m:
        return None
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + int(m.group(3))


def _elapsed_sec(start_sec: int | None, end_sec: int | None) -> int | None:
    if start_sec is None or end_sec is None:
        return None
    diff = end_sec - start_sec
    if diff < 0:
        diff += 86400
    return diff


def parse_suite_log(raw_html: str, expected_groups: list[str]) -> tuple[dict[str, dict], list[tuple[str, set[str]]], bool]:
    """Parse a multi-group log.html into per-group cases, pairs, script errors, timing, and SUITE_DONE."""
    per_group: dict[str, dict] = {
        g: {"cases": [], "pairs": [], "errors": [], "done": False, "start_sec": None, "end_sec": None}
        for g in expected_groups
    }
    global_errors: list[tuple[str, set[str]]] = []
    done_so_far: set[str] = set()
    suite_done = False
    current_group: str | None = None

    rows = raw_html.split('<div class="row')
    for row in rows[1:]:
        plain = " ".join(re.sub(r"<[^>]+>", " ", '<div class="row' + row).split())
        ts = _parse_hhmmss(plain)

        m_start = re.search(r"\[CAV_TEST\]\[GROUP_START\]\s+group=(\w+)", plain)
        if m_start:
            gid = m_start.group(1)
            current_group = gid
            bucket = per_group.setdefault(
                gid, {"cases": [], "pairs": [], "errors": [], "done": False, "start_sec": None, "end_sec": None}
            )
            if bucket["start_sec"] is None:
                bucket["start_sec"] = ts

        if is_runtime_error(plain):
            msg = plain[:320]
            if current_group is not None and current_group in per_group:
                per_group[current_group]["errors"].append(msg)
            else:
                global_errors.append((msg, set(done_so_far)))

        m_case = re.search(r"\[CAV_TEST\]\[(PASS|FAIL)\] #(\d+)\s+([^\s|]+)(?:\s*\|\s*(.*))?$", plain)
        if m_case:
            case_item = {
                "status": m_case.group(1),
                "num": int(m_case.group(2)),
                "name": m_case.group(3),
                "detail": (m_case.group(4) or "").strip(),
            }
            if current_group is not None and current_group in per_group:
                per_group[current_group]["cases"].append(case_item)

        if "[CAV_PAIR] " in plain:
            tail = plain.split("[CAV_PAIR] ", 1)[1]
            pair_item = dict(re.findall(r"(\w+)=([^\s]+)", tail))
            if current_group is not None and current_group in per_group:
                per_group[current_group]["pairs"].append(pair_item)

        m_done = re.search(r"\[CAV_TEST\]\[GROUP_DONE\]\s+group=(\w+)", plain)
        if m_done:
            gid = m_done.group(1)
            bucket = per_group.setdefault(
                gid, {"cases": [], "pairs": [], "errors": [], "done": False, "start_sec": None, "end_sec": None}
            )
            bucket["done"] = True
            bucket["end_sec"] = ts
            done_so_far.add(gid)
            if current_group == gid:
                current_group = None

        if "[CAV_TEST][SUITE_DONE]" in plain:
            suite_done = True

    return per_group, global_errors, suite_done


def run_suite_once(plans: list[dict], timeout_sec: int, stall_sec: int) -> dict:
    """Execute one or more campaign plans in a single game launch via Strategy A with full save/ZIP protection."""
    suite_groups = [g for p in plans for g in p["groups"]]

    def refused(rc: int) -> dict:
        return {"rc": rc, "groups": {}, "global_errors": [], "seconds": 0, "log": None, "watch_fail": ""}

    if not LAUNCHER_EXE.exists():
        print(f"ERROR: bb-launcher-gog.exe not found at {LAUNCHER_EXE}", file=sys.stderr)
        return refused(2)
    if get_game_pids():
        print("ERROR: BattleBrothers.exe or bb-launcher-gog.exe is already running; close it first.", file=sys.stderr)
        return refused(2)

    # Pre-check compilation & save guard for common.nut and every included group before touching data\.
    ok_common, msg_common = compile_nut(TESTS_DIR / "common.nut")
    if not ok_common:
        print(f"ERROR: compile failed for common.nut: {msg_common}", file=sys.stderr)
        return refused(2)
    for gid in suite_groups:
        ok_sq, msg_sq = compile_nut(TESTS_DIR / GROUPS[gid]["file"])
        if not ok_sq:
            print(f"ERROR: compile failed for {gid}: {msg_sq}", file=sys.stderr)
            return refused(2)

    zip_bytes = build_suite_zip_bytes(plans)
    tag = suite_groups[0] if len(suite_groups) == 1 else "suite"
    tmp_zip = DATA_DIR / f"z_tmp_cavalry_test_{tag}.zip"
    if tmp_zip.exists():
        print(f"ERROR: stale temp package exists: {tmp_zip}", file=sys.stderr)
        return refused(2)

    zips_before = sorted(p.name for p in DATA_DIR.glob("*.zip"))
    saves_before = snapshot_protected_files()
    settings_before = read_settings_files()
    old_log_bytes = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    began = time.monotonic()
    game_job = TestGameJob()
    raw_log = ""
    watch_fail = ""
    suite_done = False

    plan_desc = " -> ".join(f"[{p['kind']}:{'+'.join(p['groups'])}]" for p in plans)
    print(f"\n=== Running Live Suite (1 launch, {len(plans)} campaign(s), {len(suite_groups)} group(s)): {plan_desc} ===")
    print(f"  Protected snapshot: {len(saves_before)} files hashed; data\\ zips before={len(zips_before)}")

    try:
        tmp_zip.write_bytes(zip_bytes)
        if LOG_PATH.exists():
            LOG_PATH.unlink()

        game_job.start([str(LAUNCHER_EXE), "-kaesetoast", "-nosound"], DATA_DIR.parent)

        start = time.monotonic()
        last_progress = start
        tail = LiveLogTail()
        seen_window = False
        lowered_window = False
        miss_window = 0
        prev_err_count = 0
        reported_done: set[str] = set()
        plan_ends = {p["groups"][-1] for p in plans}
        transition_at = None
        err_burst: deque[float] = deque(maxlen=8)

        while time.monotonic() - start < timeout_sec:
            time.sleep(0.5)
            now = time.monotonic()
            live = game_job.pids()

            txt = tail.poll(LOG_PATH)
            if tail.crashed:
                watch_fail = "Native critical exception in log.html"
                break
            if txt:
                last_progress = now
                for m_gd in re.finditer(r"\[CAV_TEST\]\[GROUP_DONE\]\s+group=(\w+)\s+pass=(\d+)\s+fail=(\d+)\s+total=(\d+)", txt):
                    gd_id = m_gd.group(1)
                    if gd_id not in reported_done:
                        reported_done.add(gd_id)
                        if gd_id in plan_ends:
                            transition_at = now
                        elapsed = int(now - start)
                        print(f"  [LIVE +{elapsed:3d}s] {gd_id} done: pass={m_gd.group(2)} fail={m_gd.group(3)} total={m_gd.group(4)}")
                # The VM can emit garbage collection or texture messages indefinitely
                # while a result screen is stuck. Only a new campaign counts here.
                if transition_at is not None and any(
                    group not in reported_done
                    for group in re.findall(r"\[CAV_TEST\]\[GROUP_START\]\s+group=(\w+)", txt)
                ):
                    transition_at = None
                if "[CAV_TEST][SUITE_DONE]" in txt:
                    suite_done = True
                    break
                err_cnt = tail.errors
                if err_cnt > prev_err_count:
                    for _ in range(min(8, err_cnt - prev_err_count)):
                        err_burst.append(now)
                    prev_err_count = err_cnt
                    if len(err_burst) == 8 and (err_burst[-1] - err_burst[0]) <= 6.0:
                        watch_fail = "Repeated Script Error burst in log.html"
                        break

            if has_sfml_window(live):
                seen_window = True
                miss_window = 0
                if not lowered_window:
                    lowered_window = lower_sfml_window(live)
            elif seen_window:
                miss_window += 1
                if miss_window >= 6:  # 3s grace for minimize/fullscreen transitions
                    watch_fail = "SFML_Window closed before [CAV_TEST][SUITE_DONE]"
                    break

            if transition_at is not None and now - transition_at > stall_sec:
                watch_fail = f"Timed out after {stall_sec}s waiting for the next campaign"
                break
            if now - last_progress > stall_sec:
                watch_fail = f"Log stalled with no growth for {stall_sec}s"
                break

        if not suite_done and not watch_fail:
            watch_fail = f"Timed out after {timeout_sec}s"
    finally:
        raw_log = finish_game(game_job, tmp_zip, old_log_bytes)

    total_sec = round(time.monotonic() - began)

    # Post-run invariants: data\ strictly restored & zero SHA-256 drift on saves/config.
    zips_after = sorted(p.name for p in DATA_DIR.glob("*.zip"))
    drifts = verify_protected_files(saves_before)
    restored = restore_settings_files(settings_before)
    per_group, global_errors, parsed_suite_done = parse_suite_log(raw_log, suite_groups)

    if watch_fail:
        print(f"  [WATCHDOG] {watch_fail}", file=sys.stderr)
    if zips_after != zips_before or len(zips_after) != EXPECTED_OFFICIAL_ZIP_COUNT:
        print(f"  [DATA_DRIFT] zips_after={len(zips_after)} expected={EXPECTED_OFFICIAL_ZIP_COUNT}", file=sys.stderr)
        return refused(3)
    if drifts:
        print("  [SAVE_DRIFT] CRITICAL: Protected save/config hash changed!", file=sys.stderr)
        for d in drifts:
            print(f"    {d}", file=sys.stderr)
        if restored:
            print(f"    put back: {', '.join(restored)} (the test must not store settings, see g10)", file=sys.stderr)
        return refused(4)

    group_outcomes: dict[str, dict] = {}
    any_failed = False
    for gid in suite_groups:
        gdata = per_group[gid]
        cases = gdata["cases"]
        pairs = gdata["pairs"]
        serrs = gdata["errors"]
        g_global_errs = [msg for msg, finished_before in global_errors if gid not in finished_before]
        pass_n = sum(1 for c in cases if c["status"] == "PASS")
        fail_n = sum(1 for c in cases if c["status"] == "FAIL")
        g_sec = _elapsed_sec(gdata["start_sec"], gdata["end_sec"])
        if g_sec is None:
            g_sec = total_sec if len(suite_groups) == 1 else 0
        issues = evidence_errors(gid, cases, pairs, raw_log) if gdata["done"] else []
        g_ok = gdata["done"] and not (fail_n or serrs or g_global_errs or issues)
        print(f"  [{gid}] done={gdata['done']} pass={pass_n} fail={fail_n} pairs={len(pairs)} script_errors={len(serrs)} ({g_sec}s)")
        for c in cases:
            print(f"    [{c['status']}] #{c['num']:02d} {c['name']} | {c['detail']}")
        for p in pairs:
            print(f"    [PAIR] {p}")
        for se in serrs[:8]:
            print(f"    [SCRIPT_ERR] {se}")

        failures = [f"#{c['num']:02d} {c['name']}" for c in cases if c["status"] == "FAIL"]
        if serrs:
            failures.append(f"{len(serrs)} script error(s)")
        if g_global_errs:
            failures.append(f"{len(g_global_errs)} global script error(s)")
        if not gdata["done"]:
            failures.append(watch_fail or "did not finish")
        for issue in issues:
            print(f"    [EVIDENCE] {gid}: {issue}")
        failures.extend(issues)
        if not g_ok:
            any_failed = True
        group_outcomes[gid] = {
            "rc": 0 if g_ok else 1,
            "pairs": pairs,
            "retryable": not (gdata["done"] or fail_n or serrs or global_errors) and transient_watchdog(watch_fail),
            "failures": failures,
            "checks": sum(int(n) for c in cases if c["status"] == "PASS" for n in re.findall(r"checks=(\d+)", c["detail"])),
            "seconds": g_sec,
        }

    for ge, _done_set in global_errors[:8]:
        print(f"  [GLOBAL_ERR] {ge}")

    ok_suite = (suite_done or parsed_suite_done) and not watch_fail and not any_failed and len(global_errors) == 0
    dump = None
    if not ok_suite and raw_log:
        fd, dump = tempfile.mkstemp(prefix=f"cav_fail_{tag}_", suffix=".html")
        os.close(fd)
        pathlib.Path(dump).write_text(raw_log, encoding="utf-8")
        print(f"  Saved failure log copy to: {dump}")

    print(f"=== Live Suite finished in {total_sec}s (ok={ok_suite}) ===")
    return {
        "rc": 0 if ok_suite else 1,
        "groups": group_outcomes,
        "global_errors": [msg for msg, _ in global_errors],
        "seconds": total_sec,
        "log": dump,
        "watch_fail": watch_fail,
    }


class PlanBSidecar:
    """Managed lifecycle for standalone plan_b_server.exe (--standard-budget + 4-table audit) during live Plan B tests."""

    def __init__(self, enabled: bool) -> None:
        self.enabled = enabled
        self.server_exe = ROOT / "plan_b_ai" / "plan_b_server.exe"
        self.proc: subprocess.Popen | None = None
        self.temp_files: list[pathlib.Path] = []

    def __enter__(self) -> "PlanBSidecar":
        if not self.enabled:
            return self
        try:
            return self._start()
        except BaseException:
            self.__exit__(None, None, None)
            raise

    def _start(self) -> "PlanBSidecar":
        if not self.server_exe.exists():
            raise FileNotFoundError(f"Missing Plan B coprocessor executable: {self.server_exe}")
        import urllib.request

        # A separate running server owns its port. Never reuse or stop it.
        import socket
        with socket.socket() as check:
            if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
                check.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
            try:
                check.bind(("127.0.0.1", 18765))
            except OSError as exc:
                raise RuntimeError("Plan B test port 18765 is already in use. Existing process left untouched.") from exc
        for suffix in ("audit.jsonl", "out.log", "err.log"):
            fd, name = tempfile.mkstemp(prefix="cav_planb_", suffix=f"_{suffix}")
            os.close(fd)
            self.temp_files.append(pathlib.Path(name))
        audit_path, out_path, err_path = self.temp_files
        self._out_fh = out_path.open("wb")
        self._err_fh = err_path.open("wb")

        self.proc = subprocess.Popen(
            [
                str(self.server_exe),
                "--standard-budget",
                "--host",
                "127.0.0.1",
                "--port",
                "18765",
                "--audit-4table",
                str(audit_path),
            ],
            cwd=str(self.server_exe.parent),
            stdout=self._out_fh,
            stderr=self._err_fh,
            creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0,
        )
        ready = False
        for _ in range(50):
            if self.proc.poll() is not None:
                err_txt = err_path.read_text(encoding="utf-8", errors="replace")[:400]
                raise RuntimeError(f"plan_b_server.exe exited early (code={self.proc.returncode}): {err_txt}")
            try:
                with urllib.request.urlopen("http://127.0.0.1:18765/health", timeout=1.0) as resp:
                    h = json.loads(resp.read().decode("utf-8"))
                    caps = h.get("caps") or []
                    if (
                        int(h.get("pid", -1)) == self.proc.pid
                        and h.get("ok")
                        and h.get("ranker_ready")
                        and "flight1" in caps
                        and not h.get("wide_budget", True)
                        and h.get("audit_4table")
                    ):
                        ready = True
                        print(f"  [PlanB] Sidecar ready: pid={self.proc.pid} ep={h.get('ep')} caps={caps} wide_budget={h.get('wide_budget')}")
                        try:
                            warm_req = urllib.request.Request(
                                "http://127.0.0.1:18765/plan_b_decide",
                                data=b'{"modeMacro":true,"round":1,"actors":[]}',
                                headers={"Content-Type": "text/plain;charset=UTF-8"},
                                method="POST",
                            )
                            urllib.request.urlopen(warm_req, timeout=5.0).read()
                        except Exception:
                            pass
                        break
            except Exception:
                pass
            time.sleep(0.3)
        if not ready:
            raise RuntimeError("plan_b_server.exe did not become ready with flight1 + --standard-budget within 15s")
        return self

    def __exit__(self, exc_type, exc_val, exc_tb) -> None:
        if self.proc is not None:
            import urllib.request

            if self.proc.poll() is None:
                try:
                    with urllib.request.urlopen("http://127.0.0.1:18765/health", timeout=1.0) as resp:
                        owner = json.loads(resp.read()).get("pid")
                    if int(owner) == self.proc.pid and self.proc.poll() is None:
                        req = urllib.request.Request("http://127.0.0.1:18765/shutdown", data=b"{}", method="POST")
                        with urllib.request.urlopen(req, timeout=2.0) as resp:
                            resp.read()
                except Exception:
                    pass
                try:
                    self.proc.wait(timeout=4.0)
                except subprocess.TimeoutExpired:
                    self.proc.kill()
                    self.proc.wait(timeout=2.0)
            self.proc = None
        for fh_attr in ("_out_fh", "_err_fh"):
            fh = getattr(self, fh_attr, None)
            if fh is not None:
                try:
                    fh.close()
                except Exception:
                    pass
        for tf in self.temp_files:
            if tf.exists():
                try:
                    move_to_recycle_bin(tf)
                except Exception:
                    tf.unlink(missing_ok=True)
        self.temp_files.clear()


def run_live_once(group_id: str, timeout_sec: int, stall_sec: int) -> dict:
    """Execute one test group in the real game via bb-launcher-gog.exe with full save/ZIP protection."""
    def refused(rc: int) -> dict:
        return {"rc": rc, "failures": [], "checks": 0, "seconds": 0, "log": None}

    if not LAUNCHER_EXE.exists():
        print(f"ERROR: bb-launcher-gog.exe not found at {LAUNCHER_EXE}", file=sys.stderr)
        return refused(2)
    if get_game_pids():
        print("ERROR: BattleBrothers.exe or bb-launcher-gog.exe is already running; close it first.", file=sys.stderr)
        return refused(2)

    # Pre-check compilation & save guard before touching data\.
    ok_sq, msg_sq = compile_nut(TESTS_DIR / GROUPS[group_id]["file"])
    if not ok_sq:
        print(f"ERROR: compile failed for {group_id}: {msg_sq}", file=sys.stderr)
        return refused(2)

    zip_bytes = build_group_zip_bytes(group_id)
    tmp_zip = DATA_DIR / f"z_tmp_cavalry_test_{group_id}.zip"
    if tmp_zip.exists():
        print(f"ERROR: stale temp package exists: {tmp_zip}", file=sys.stderr)
        return refused(2)

    needs_plan_b = bool(GROUPS[group_id].get("needs_plan_b_server"))
    zips_before = sorted(p.name for p in DATA_DIR.glob("*.zip"))
    saves_before = snapshot_protected_files()
    settings_before = read_settings_files()
    old_log_bytes = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    began = time.monotonic()
    game_job = TestGameJob()
    raw_log = ""
    watch_fail = ""
    group_done = False

    print(f"\n=== Running Live Group '{group_id}' ({GROUPS[group_id]['title']}) ===")
    print(f"  Protected snapshot: {len(saves_before)} files hashed; data\\ zips before={len(zips_before)}")

    try:
        with PlanBSidecar(needs_plan_b):
            tmp_zip.write_bytes(zip_bytes)
            if LOG_PATH.exists():
                LOG_PATH.unlink()

            game_job.start([str(LAUNCHER_EXE), "-kaesetoast", "-nosound"], DATA_DIR.parent)

            start = time.monotonic()
            last_progress = start
            tail = LiveLogTail()
            seen_window = False
            lowered_window = False
            miss_window = 0
            prev_err_count = 0
            err_burst: deque[float] = deque(maxlen=8)

            while time.monotonic() - start < timeout_sec:
                time.sleep(0.5)
                now = time.monotonic()
                live = game_job.pids()

                txt = tail.poll(LOG_PATH)
                if tail.crashed:
                    watch_fail = "Native critical exception in log.html"
                    break
                if txt:
                    last_progress = now
                    if "[CAV_TEST][GROUP_DONE]" in txt:
                        group_done = True
                        break
                    err_cnt = tail.errors
                    if err_cnt > prev_err_count:
                        for _ in range(min(8, err_cnt - prev_err_count)):
                            err_burst.append(now)
                        prev_err_count = err_cnt
                        if len(err_burst) == 8 and (err_burst[-1] - err_burst[0]) <= 6.0:
                            watch_fail = "Repeated Script Error burst in log.html"
                            break

                if has_sfml_window(live):
                    seen_window = True
                    miss_window = 0
                    if not lowered_window:
                        lowered_window = lower_sfml_window(live)
                elif seen_window:
                    miss_window += 1
                    if miss_window >= 6:  # 3s grace for minimize/fullscreen transitions
                        watch_fail = "SFML_Window closed before [CAV_TEST][GROUP_DONE]"
                        break

                if now - last_progress > stall_sec:
                    watch_fail = f"Log stalled with no growth for {stall_sec}s"
                    break

            if not group_done and not watch_fail:
                watch_fail = f"Timed out after {timeout_sec}s"
    finally:
        raw_log = finish_game(game_job, tmp_zip, old_log_bytes)

    # Post-run invariants: data\ strictly restored & zero SHA-256 drift on saves/config.
    zips_after = sorted(p.name for p in DATA_DIR.glob("*.zip"))
    drifts = verify_protected_files(saves_before)
    restored = restore_settings_files(settings_before)
    cases, pairs, script_errors, parsed_done = parse_log_results(raw_log)

    pass_n = sum(1 for c in cases if c["status"] == "PASS")
    fail_n = sum(1 for c in cases if c["status"] == "FAIL")
    print(f"  Result: done={group_done or parsed_done} pass={pass_n} fail={fail_n} pairs={len(pairs)} script_errors={len(script_errors)}")
    for c in cases:
        print(f"    [{c['status']}] #{c['num']:02d} {c['name']} | {c['detail']}")
    for p in pairs:
        print(f"    [PAIR] {p}")
    for se in script_errors[:8]:
        print(f"    [SCRIPT_ERR] {se}")

    if watch_fail:
        print(f"  [WATCHDOG] {watch_fail}", file=sys.stderr)
    if zips_after != zips_before or len(zips_after) != EXPECTED_OFFICIAL_ZIP_COUNT:
        print(f"  [DATA_DRIFT] zips_after={len(zips_after)} expected={EXPECTED_OFFICIAL_ZIP_COUNT}", file=sys.stderr)
        return refused(3)
    if drifts:
        print("  [SAVE_DRIFT] CRITICAL: Protected save/config hash changed!", file=sys.stderr)
        for d in drifts:
            print(f"    {d}", file=sys.stderr)
        if restored:
            print(f"    put back: {', '.join(restored)} (the test must not store settings, see g10)", file=sys.stderr)
        return refused(4)

    # Keep a diagnostic copy in TEMP on failure. The original user log is already restored.
    done = group_done or parsed_done
    issues = evidence_errors(group_id, cases, pairs, raw_log) if done else []
    for issue in issues:
        print(f"    [EVIDENCE] {group_id}: {issue}")
    ok_all = done and not (watch_fail or fail_n or script_errors or issues)
    dump = None
    if not ok_all and raw_log:
        fd, dump = tempfile.mkstemp(prefix=f"cav_fail_{group_id}_", suffix=".html")
        os.close(fd)
        pathlib.Path(dump).write_text(raw_log, encoding="utf-8")
        print(f"  Saved failure log copy to: {dump}")

    failures = [f"#{c['num']:02d} {c['name']}" for c in cases if c["status"] == "FAIL"]
    if script_errors:
        failures.append(f"{len(script_errors)} script error(s)")
    if watch_fail:
        failures.append(watch_fail)
    return {
        "rc": 0 if ok_all else 1,
        "pairs": pairs,
        "retryable": not (done or fail_n or script_errors) and transient_watchdog(watch_fail),
        "failures": failures + issues,
        "checks": sum(int(n) for c in cases if c["status"] == "PASS" for n in re.findall(r"checks=(\d+)", c["detail"])),
        "seconds": round(time.monotonic() - began),
        "log": dump,
    }


def package_hashes() -> dict[str, str]:
    """SHA-256 of every ZIP the tested game loads, test packages aside."""
    return {p.name: sha256_file(p) for p in sorted(DATA_DIR.glob("*.zip")) if not p.name.startswith(("z_tmp_", "zz_tmp_"))}


def digest(parts: dict[str, str]) -> str:
    return hashlib.sha256(json.dumps(parts, sort_keys=True).encode("utf-8")).hexdigest()[:16]


def tests_digest(group_id: str) -> str:
    """Everything a group injects; line endings do not count."""
    files = (TESTS_DIR / "common.nut", TESTS_DIR / GROUPS[group_id]["file"], pathlib.Path(__file__))
    parts = {f.name: f.read_text(encoding="utf-8") for f in files}
    if GROUPS[group_id].get("needs_plan_b_server"):
        backend = ROOT / "plan_b_ai"
        for file in backend.iterdir() if backend.is_dir() else []:
            if file.is_file() and file.suffix.lower() in {".exe", ".dll", ".bin", ".onnx"}:
                parts["backend/" + file.name] = sha256_file(file)
        parts.setdefault("backend/plan_b_server.exe", "missing")
    return digest(parts)


def load_results() -> dict:
    try:
        return json.loads(RESULTS_PATH.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def save_results(results: dict) -> None:
    RESULTS_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = RESULTS_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(results, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    tmp.replace(RESULTS_PATH)


def live_origin(packages: dict[str, str]) -> str:
    """Commit the live packages were built from, as recorded by deploy.py."""
    try:
        snapshot = ROOT / json.loads((MOD_SRC / "manifest.json").read_text(encoding="utf-8"))["snapshot"]
        source = json.loads((snapshot / "active_source.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return "unknown"
    return source["origin"] if source.get("packages") == packages else "unknown"


def already_passed(group_id: str, packages: dict[str, str]) -> bool:
    """The last result of this group is a pass with exactly these packages and these tests."""
    entry = load_results().get(group_id, {})
    good, bad = entry.get("last_pass"), entry.get("last_fail")
    if not good or good["packages"] != digest(packages) or good["tests"] != tests_digest(group_id):
        return False
    return not (bad and bad["packages"] == good["packages"] and bad["time"] > good["time"])


def store_verdict(group_id: str, packages: dict[str, str], origin: str, result: dict, previous: list[dict]) -> None:
    """Record one final verdict, including any preceding infrastructure interruptions."""
    record = {
        "time": datetime.now().isoformat(timespec="microseconds"), "origin": origin, "packages": digest(packages),
        "tests": tests_digest(group_id), "checks": result["checks"], "seconds": result["seconds"],
    }
    if result.get("pairs"):
        record["pairs"] = result["pairs"]
    results = load_results()
    entry = results.setdefault(group_id, {})
    if result["rc"] == 0:
        entry["last_pass"] = record
        if previous:
            earlier = [f for run in previous for f in run["failures"]]
            entry["flaky"] = (entry.get("flaky", []) + [{**record, "failures": earlier, "log": previous[0]["log"]}])[-10:]
            print(f"  [FLAKY] {group_id} passed after an interrupted run: {'; '.join(earlier)}")
    else:
        entry["last_fail"] = {**record, "failures": result["failures"], "log": result["log"]}
    save_results(results)


def finish_group(group_id: str, initial: dict, timeout_sec: int, stall_sec: int, retries: int,
                 packages: dict[str, str], origin: str) -> int:
    """Retry a transient launch or watchdog interruption, never a failed assertion or a script error."""
    result = initial
    earlier = []
    while result["rc"] == 1 and result.get("retryable") and len(earlier) < retries:
        earlier.append(result)
        print(f"  [RETRY] {group_id} interrupted: {'; '.join(result['failures'])}. Retrying in isolation.")
        result = run_live_once(group_id, timeout_sec, stall_sec)
    if result["rc"] in (0, 1):
        store_verdict(group_id, packages, origin, result, earlier)
    return result["rc"]


def run_live_group(group_id: str, timeout_sec: int | None = None, stall_sec: int = 120, retries: int = 1,
                   packages: dict[str, str] | None = None, origin: str | None = None) -> int:
    """Run a group in isolation and record its result."""
    timeout_sec = timeout_sec or GROUPS[group_id].get("timeout", DEFAULT_TIMEOUT)
    packages = packages or package_hashes()
    result = run_live_once(group_id, timeout_sec, stall_sec)
    return finish_group(group_id, result, timeout_sec, stall_sec, retries, packages, origin or live_origin(packages))


def run_live_groups(group_ids: list[str], timeout_sec: int | None = None, stall_sec: int = 120, retries: int = 1,
                    packages: dict[str, str] | None = None, origin: str | None = None) -> tuple[int, list[str]]:
    """Batch compatible groups. Keep standalone benchmarks out of failed deployments."""
    if not group_ids:
        return 0, []
    packages = packages or package_hashes()
    origin = origin or live_origin(packages)
    plans, standalone = plan_campaigns(list(dict.fromkeys(group_ids)))
    failed: list[str] = []
    if plans:
        groups = [g for p in plans for g in p["groups"]]
        limit = timeout_sec or max(DEFAULT_TIMEOUT, 120 + sum(GROUPS[g].get("timeout", 180) for g in groups))
        batch = run_suite_once(plans, limit, stall_sec)
        if batch["rc"] not in (0, 1):
            return batch["rc"], groups

        # A failure after the last GROUP_DONE (e.g. during cleanup) must not
        # become a successful deployment or a reusable cached pass.
        outcomes = batch["groups"]
        unmatched_failure = batch["rc"] and not any(r["rc"] for r in outcomes.values())
        for gid in groups:
            result = dict(outcomes.get(gid, {"rc": 1, "failures": ["missing group output"], "checks": 0, "seconds": 0}))
            result["log"] = batch["log"]
            if unmatched_failure or batch["global_errors"]:
                result.update(rc=1, retryable=False)
                result["failures"] = [*result.get("failures", []), "suite verification failed"]
            limit = timeout_sec or GROUPS[gid].get("timeout", DEFAULT_TIMEOUT)
            rc = finish_group(gid, result, limit, stall_sec, retries, packages, origin)
            if rc not in (0, 1):
                return rc, failed + [gid]
            if rc:
                failed.append(gid)

    if failed and standalone:
        print(f"  [BLOCKED] Skipping standalone tests after batch failure: {', '.join(standalone)}")
    else:
        for gid in standalone:
            rc = run_live_group(gid, timeout_sec=timeout_sec, stall_sec=stall_sec, retries=retries,
                                packages=packages, origin=origin)
            if rc not in (0, 1):
                return rc, failed + [gid]
            if rc:
                failed.append(gid)
                remaining = standalone[standalone.index(gid) + 1:]
                if remaining:
                    print(f"  [BLOCKED] Skipping long tests after {gid} failed: {', '.join(remaining)}")
                break
    return (1 if failed else 0), failed


def cmd_status() -> int:
    """Print the last pass of each group and whether it covers the packages in data\\."""
    packages = package_hashes()
    results = load_results()
    print(f"=== Live test results; data\\ was built from: {live_origin(packages)} ===")
    for gid in sorted(GROUPS):
        entry = results.get(gid, {})
        good, bad = entry.get("last_pass"), entry.get("last_fail")
        note = "current" if already_passed(gid, packages) else "other version" if good else "never passed"
        line = f"{gid:4s} {note:14s}"
        if good:
            line += f" passed {good['time']} ({good['checks']} checks, {good['seconds']} s) from {good['origin']}"
        if bad and (not good or bad["time"] > good["time"]):
            line += f" | FAILED {bad['time']} from {bad['origin']}: {'; '.join(bad['failures'])}"
        if entry.get("flaky"):
            line += f" | flaky {len(entry['flaky'])}x, last {entry['flaky'][-1]['time']}"
        print(line)
    return 0


def use_game(game_dir: pathlib.Path, tests_dir: pathlib.Path | None = None) -> None:
    """Test the packages of another game folder. The launcher stays the one in the real game folder."""
    global DATA_DIR, TESTS_DIR, EXPECTED_OFFICIAL_ZIP_COUNT
    DATA_DIR = pathlib.Path(game_dir).resolve() / "data"
    EXPECTED_OFFICIAL_ZIP_COUNT = expected_package_count(DATA_DIR)
    if tests_dir:
        TESTS_DIR = pathlib.Path(tests_dir).resolve()


def resolve_groups(raw_group: str) -> list[str]:
    out: list[str] = []
    for part in raw_group.split(","):
        key = part.strip().lower()
        if not key:
            continue
        if key in GROUP_ALIASES:
            out.extend(GROUP_ALIASES[key])
        elif key in GROUPS:
            out.append(key)
        else:
            raise ValueError(f"Unknown group '{part}'. Valid: {', '.join(sorted(list(GROUPS.keys()) + list(GROUP_ALIASES.keys())))}")
    if not out:
        raise ValueError("No test groups specified")
    return list(dict.fromkeys(out))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Pale Sovereign Cavalry System Automated Verification Runner (Section 12 & 12.2)")
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--list", action="store_true", help="Print the original Section 12 matrix and all current live case numbers")
    mode.add_argument("--compile-check", action="store_true", help="Compile all test .nut files with sq.exe and verify save guards")
    mode.add_argument("--dry-run", action="store_true", help="Compile-check + in-memory ZIP packaging audit (zero data\\ writes, zero launches)")
    mode.add_argument("--group", metavar="ID", help="Run live test groups (comma-separated, e.g. g1a,g1b,g6 or standard) via bb-launcher-gog.exe")
    mode.add_argument("--all", action="store_true", help="Run all local client groups, including the frontier probes")
    mode.add_argument("--status", action="store_true", help="Show the last pass of each group and the commit it belongs to")
    ap.add_argument("--timeout", type=int, help=f"Wall timeout in seconds (default: auto for suite / {DEFAULT_TIMEOUT} per group, g8 1500)")
    ap.add_argument("--retries", type=int, default=1, help="Isolated retries for watchdog interruption only (default: 1)")
    ap.add_argument("--stall", type=int, default=120, help="Log stall timeout in seconds (default: 120)")
    ap.add_argument("--isolated", action="store_true", help="Force legacy one-launch-per-group execution instead of Strategy A single launch")
    args = ap.parse_args(argv)

    if args.list:
        return cmd_list()
    if args.compile_check:
        return cmd_compile_check(dry_run=False)
    if args.dry_run:
        return cmd_compile_check(dry_run=True)
    if args.status:
        return cmd_status()

    group_list = [g for g in GROUPS if g not in {"g8", "g13"}] if args.all else resolve_groups(args.group)
    if args.isolated:
        overall_rc = 0
        for gid in group_list:
            rc = run_live_group(gid, timeout_sec=args.timeout, stall_sec=args.stall, retries=args.retries)
            if rc != 0:
                overall_rc = rc
                if rc in (3, 4):
                    break
        return overall_rc

    rc, _failed = run_live_groups(group_list, timeout_sec=args.timeout, stall_sec=args.stall, retries=args.retries)
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
