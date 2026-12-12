# 亡灵主宰起源与重铸扩展

[English](README.md)

当前源码对应早期开发版本 V2.1.0（2026-12-12 更新），包含亡灵主宰 2.0.0、背景专属特技 1.6.20、死灵 × 配件兄弟 1.6.5、配件兄弟 × 潘多拉兼容补丁 1.2.6 以及自动战斗 AI Gen 87 正式版（含 Gen 88 Stage 1 `#01–#64` 全量物理、实机回传与重搜协议审计闭环）。

这是一个围绕《战场兄弟》（Battle Brothers）亡灵主宰起源及 Reforged（重铸）扩展制作的模组合集。玩家扮演一位重建战团的死灵法师，招募常驻亡灵，体验分支成长、原创事件、技能、美术和战役机制。

## 玩法特色

- 在勇士与天灾两条路线中作出选择，各自拥有不同的亡灵成长方式和资源机制；常驻亡灵升阶为勇士路线专属。
- 征召并培养常驻亡灵，含常驻灵体「无根幽魂」（物理抗性、可握武器禁穿护甲与副手、10 项专属特质与联动头衔、7 层「幽冥本能」特技组、勇士路线 6 分支升阶、**对照原版与重铸女妖画风重制的 7 类纯灵体幽灵与 T1 → T2 → T3 阶梯压迫感，每类配备 10 款头部 × 5 款无甲无袍纯灵体胸像［共 105 部件 / 350 组合］**、**4 项常驻幽灵大地图随机事件**与油画横幅、**阵亡直接化雾消散不留尸骸且不可复活**及亡灵全员免疫「赤身裸体」）、**常驻亡灵升阶后取消升级属性减半（恢复全额常规与天赋星成长）**、**全四系（含远程骷髅系）统一升阶退级与当前级经验比例保留规则**（默认扣 `6` 级，3 级防腐师扣 `4` 级）、**方案 A 3 秒可跳过常驻亡灵升阶动画**（实时旧/新立绘剪影闪烁蜕变 + 手绘旋转骨灰法阵 `pale_promo_sigil.png` + 分系/分阶配色魂火粒子与冲击波 + 同步音效 + 点击/`Esc`/空格即时跳过）、全常驻亡灵统一 **80 / 90 / 100** 决心阶梯（复活尸体僵尸固定 **80** 决心）与全系二轮平衡校准（含锁魂者近战 −2 / 近防 −5 / 决心 **85–105** 及带永久伤活人兄弟「生前契约仪式」击杀数 **`> 5`** 门槛）、按潘多拉体系重做的 5 名专属随从（6 级 3 阶经验制、行尸/骷髅/灵体分系强化、V2.0.0 柔化缩放与防遮挡 `free_slot z-index:20` 及掘墓人首领即时+兜底经验升级修复）、全量 **318 款自定义亡灵躯干 `*_injured` 受伤覆盖层**（`pale_undead_injured.brush`）、全野外营地按红装概率独立掉锁链/魂玉/封魂灵匣与战后自动弹窗（「遗址古藏」「营地密藏」「两把军铲」）、复活 45% 血与生前剩余护甲、导师消耗防腐尸骸续召僵尸/骷髅降至 `2` 点、千魂法杖衰弱术 4 AP、默认升阶尸骸消耗 12、以及暗黑融合近战武器触及距离词条（`−1` 至 `+3`）。
- 迎战宿敌阵营**「净世圣教军」（`PaleCrusaders`）**并攻克唯一传奇总部**「净世圣廷」**：默认仅在亡灵主宰战役立誓后激活（MSU「圣教军扩展」可自定义开关与强度），按战役天数与恶名分 6 档（`150–500` 资源）派出讨伐巡逻队；包含 11 类专属兵种（含传奇首领大审判官·奥勒留与护教圣骑士冠军）、专属战术地块 `pale_holy_fire`（灼烧亡灵并压制不死再生）、12 项圣教军专属技能及配套 **10 项主动技能 2× 高清粒子特效图集**（`pale_crusader_fx.brush` + `crusader_fx.nut`）、10 件传奇/具名武器盾甲（带亡灵禁穿与古堡亵渎转化机制）、4 项新吞魂特质，以及 **100 天后触发的终局野心「报仇雪恨」（`avenge_sanctum`）**（攻陷净世圣廷奖励 500 声望、3000 皇冠、2 金锭/2 魂玉/2 锁魂链、储量上限与现值 +15、渎圣重铸费用减半、全军对圣教军伤 +10% 且受神圣伤害 −15%）。
- 探索 32 项原创大地图事件（含 4 项常驻幽灵事件）、9 项专属野心、油画事件横幅与技能图标及战役机制，包括建立亡灵古堡与 **20–30 人、原地保底 ≥ 2 名冠军（高阶 3–5 名）的要塞与古堡精锐 3 波讨伐军**，以及 **81 张** `2560×1440`（2K）叙事油画载入图（含 46 张按实装常驻行尸/幽灵贴图多元重绘的主角军阵插画、全起源通用达库尔营地/野外教徒，以及 6 张圣教军野战讨伐与净世圣廷进退战）。
- 稳定性与跨模组修复：修复 Reforged 0.9.3 霜灵神殿坏掉落与 EIMO 智能拾取 `null` 战利品导致的战后卡结算界面；修复多罐子与俘虏招募后 `PlaceInFormation == 255` 导致的名册点击无反应（含既有存档自愈）；修复黑金字塔野兽/吸血鬼冠军进战降级问题，并为黑金字塔恐狼冠军（`04/05`）与木乃伊冠军（`08–13`）补齐复活/驱役/锁魂映射及 23 条目专属亡灵贴图（`bgp_necro_bp_champions.brush`）与 4 套专属复活/宠物封装类；同步将「鹰眼」强化爆头几率由 `+20%` 调整为 **`+10%`**。
- 野兽与亡灵宠物平衡（V1.6.0–V2.1.0）：野生野兽宠物与亡灵宠物默认生命上限相比模板降低 40%，且经「驯服」或「驱役亡灵」获得的新宠物均随机附带 1 处永久伤（支持在 MSU 设置「配件兄弟 → 驯兽」中开关 `PetTamePermanentInjury`，默认开启；独立红字展示，100% 兼容旧档；可在「亡者的营地」消耗 8 点防腐尸骸移除永久伤；商店战犬、炼金战狼/恐惧战狼、白灵及锁链单位不变）；兄弟成功驯服普通野兽后同样进入 **3 天「驯化野兽」虚弱状态**（全 8 项核心属性 `−50%`、行动点 `−3`，与亡灵法师「驯化亡灵」效果一致且互斥不叠加）。
- 使用整合包改进后的自动战斗（**Gen 87 全技能 16 槽协议 × `G87H` 双头阶段软解耦 × 敌方行为克隆 v3 RTX 4090 架构**：`10.0M` 双头反对称真实后继网络 `HexAfterstateNetGen84(F_ENT=54)` TensorRT FP16 引擎 + **`G87H` 纯 CPU 双专家先验头**［开局/接敌软插值 `effective_phase_eb_g_open`，镜像局、远程单位及敌方 `>=2` 远程威胁下自动归零］+ **Stage 2 类别保护 A 类刹车保底席位**［`DEFAULT_S2_BRAKE_SLOT = true`，前 6 名全被进攻/前移占满时自动保留第 6 席给最优 `wait/hold_pass/move_cover/move_retreat`］，冻结权重 `gen87_afterstate.pt` (`E18DBEBDF1D6`) / `.onnx` (`13F8B2DA064F`) / `_head.bin` (`B3E8EB8F842F`)，5 生态 + 独狼 GPU 精确反对称 `0.00e+00`，`B=64 P50=3.196 ms`，`B=128 P50=5.818 ms`，PyTorch FP32 vs TRT FP16 `max_val_err=0.00036`；纯 CPU 56 维 `EBC2` 敌方行为克隆 v3 `enemy_bc_v3.bin`［`70E2008AD867`，`7,884 B`，117 场 / 10,440 样本，Holdout Top-1 `61.93%`（较手写 `+20.20 pp`），Top-3 `92.58%`，NLL `0.9459` vs v2 `0.9559`，非移动 NLL `0.8310 < 0.90`，单核吞吐开销 `-5.25%`］；`protocol_version="gen87.skillslot16_bag2_ebc3.v1"` 全面补齐 `[SkillSlot; 16]` 13+ 技能零截断、`[BagWeaponSlot; 2]` 背包具名副武器真实属性、逐角色 `mvC` 地形步耗、零二次折算、`terrain.swamp` 浅水/沼泽跨格动态 `×0.75`/`÷0.75` 攻防与脱困还原（`inSwp`/`immSwp`）、围攻实机协议补传（`hasBStab`/`hasLR` 含长柄要求/`surrB`/`surrD`）、重铸 0.9.3 独狼 `perk.lone_wolf` 搜索树内动态 `×1.15`/`÷1.15` 激活/破功（`d=1: 0, d=2: <=1`，`lwAct`）、枪墙 `kind=35` 队友遮挡与接敌后 1:1 对齐及 `isFormationUndead` 荒坟守卫/尸妖王与技能召唤骷髅/僵尸高地迷雾协同（尸体复活亡灵保持自由冲锋），并补齐实机镜像复盘修复（未装填弩有箭/空箭区分与撤退保留装填 AP、重弩手防对已贴身 3 格外敌军乱撤与前冲越线、`rf_take_aim` 同回合开火 AP/疲劳与弩掩体目标门控、双手大剑 `rf_sweeping_strikes` 群攻破盾评估与 `rf_passing_step` 防无后续孤立突进、同远程高地前缘盾卫守坡及旗手先靠拢溃散队友再吹号），并打通通用副攻槽 `SSID_SECONDARY_ATTACK`（`kind=10`）、第 2–4 类 Reforged 职业/军官/剑圣/炼金炸弹/队友解救/放狗/BGP/特殊怪物 Min 节点扩展（`kinds 58..=79`）、二次重搜解封及 `PERK2_THROUGH_THE_RANKS` / `|ΔLevel|<=1` / `SSLOT_FL_LIVE_CHECKED` 合法性校验，以及 **14 项技能与协议核查全量修复**（全子技能独立 `SSID_*` `76..=112` 彻底消除 `rf_command`/`rf_encourage`/炸弹/姿态/号令/增益/救援槽位覆写、`rf_command` 目标 AP 严守上限与 `EFF_RF_COMMANDED` 防重复 + `rf_encourage` 士气差 `>= 距离` 与每回合 1 次、`rf_adjust_dented_armor` 自己/盟友仅移除 `EFF_DENTED_ARMOR` 不加甲耐久并补全候选、剑圣姿态改读主动技能 `m.IsOn` + 补齐大师击 `65/3` 候选与 `rf_swordmaster_push_through`/`unleash_direwolf` 执行、三枚印记拆分独立 1/战并与 `bgp_discerning`/`EFF_BGP_VESSEL` 彻底解耦、投石索炼金瓶双配 `actives.sling_*` 与 `actives.rf_sling_*`、圣教军 9 项主动技能独立 `SSID_CRUS_*` 与 `MON_CRUSADER_KIND (79)` 及技能书 `sb_heal_skill`/`sb_miracle_skill`/`pale_marrow_paste`/`rf_ancestral_summons`、首个可用 `SSID_SECONDARY_ATTACK` 保护且移除 `attack_alt` 静默退回主攻、亡灵再生/仆从回血回甲与 `"perks":[]` 透传、`perk.pale_ud_soften_blows` 同回合首击 `-25%` 次数消耗、`hasJug`/`hasIJug` 铁巨像直线冲锋增伤及 `perk.rf_bloodlust` 既有层数 `bldSt` 反向解烘防双重乘算）、**`plan_b_server.exe` PE 与全线程池 16 MiB 栈容扩容**（根治 Windows 默认 1 MiB 栈在 TensorRT FP16 下的栈溢出）、**双端实机战术精修**（盾卫高地合阵防角落脱节、按真实射程/先手轮次举盾与 2 格直走替换位、`perk.rf_en_garde` 接战势协议同步与回合结束免费反击物理、剑盾开反击窗口筛选与 `48/58/68%` 动态低命中避敌方反击及交战区 `Wait`/`Hold-Pass` 出口、长柄 Phase-1 轮次同步与敌方 `Split/Reap/Swing` 攻前 1 格零降刀侧移、旗手先靠拢再吹号、健康近战禁 `Footwork`/后坡回撤与中盘 3 步绕行、单手锤抗重甲合围与残局防徒劳追逃/禁踩人尸（`isPendingResurrection` 精确自复活尸体识别与纯生者对局神经 `col 51`/尸体 Token 隔离，以及面向被我方 `ZoC` 卡住溃逃堵路敌军的 1 步顺手补刀、Paired-CRN 平手显式出刀与客户端禁 0 攻击绕墙）、重弩五维输出保障及 `headArmor` 卡顿修复）以及**实机左下角实时运算 HUD**（`rollout_bridge.js` + `micro_rollout.nut`，MSU `bgpShowPlanBHud` 默认开，自动展示双方兵力血甲、AI 胜势评估、推演次数、Top-3 `Q` 候选与决策流并自适应联机 Gen 87 / 离线 Plan A），以及 **Gen 88 Stage 1 `#01–#64` 全量物理、实机回传与重搜协议审计闭环**（`#07` 实机探针确认 5 种重铸投石索炼金瓶真实 ID + `#16..=#44` 二/三轮战斗、特技、解烘与实机状态回传全闭环 + `#45..=#64` 第四轮特技/双毒拆轨/特殊怪物数值实机主菜单探针校对，`protocol_version="gen88.audit44.v1"`，常规 `500 ms` / 危急帧 `1000 ms` 动态预算与前端 `1500 ms` 超时，严格保持 `F_ENT=54` / `F_CAND=32` / `SkillSlot=12B` 以零改动兼容冻结 Gen 87 权重），**`164/164` Rust 确定性单测全过**；同口径真甲 `dev96_gen86 (1000 sims, EBC v3)` 录得 **`87.50% (84/96, CD=3.078, TO=0, 最弱 81.2%)`**［较冻结 G86 `+6.25 pp / -0.860 CD / 6 胜 0 负`］；冻结后严格一次性零重叠真甲盲测 `blind300_gen87 (B27B55FE5082, 1000 sims)` 录得 **`77.00% (231/300, CD=4.474, TO=1, 最弱起源 LoneWolf 70.0% [+10.0 pp vs G86])`**［较冻结 G86 `+3.00 pp (+9 净胜) / -0.210 CD`，较 Plan A `+33.33 pp (+100 胜) / -4.083 CD`］；纯强攻 `Pure Aggro dev96` `81.25% (78/96)`；6 起源真甲主客水平镜像 36 场 `15 胜 1 平 20 负 (43.06%，其中中后期 13 胜 1 平 10 负 = 56.25% 胜出)`；单场串行 `435 ms` 延迟 `90.62% (29/32), P50=265.4 ms / P95=440.0 ms / Max=443.1 ms <= 500 ms (AvgSims=1,325.5, +11.2% vs G86)`；跨 6 起源 `24+1` 真机实测在线完赛 `24/24`、总自然胜 **`19/24 (79.17%, 较 G86 +4.17 pp)`**［5 活人起源 `micro=0` 下 `15/20 (75.0%)`（农夫 `4/4`、佣兵 `3/4`、角斗士 `3/4`、达库尔 `3/4`、独狼 `2/4`）+ 亡灵主宰 `4/4 (100%)`，合计 **`3,312/3,312 = 100.0%` HTTP 命中、`0` 超时、`0` 模组/AI 报错**；`autosave` 达库尔复测 `0` 报错、`backrowSW=0`、全队 7 人与荒坟守卫同步登顶 `L1` 守坡与破守推进；离线 Plan A `1/1`，`stepMax=1.778 ms`；19 ZIP 纯净主菜单冒烟 `0` 报错；三大遥测硬门禁全过 `nonempty_tq=99.32%`、`0` 空架矛、`0` 单骑 0-AP 冲脸］，且 `3,679` 实机帧 `enemy_bc_v3.bin` 双向 Live-Replay Diff 将古亡灵落点精确命中由 `24.8%` 提升至 **`34.8% (+10.0 pp)`** 并使 `step_and_attack` AP 与 `mentor_ce` 伤害误差彻底退出 Top-25［整体 `51.7% / 1.00 格`］），配合纯 Squirrel Plan A 正式底座（`G82LivingTactics = true`，支持严格零迷雾越界公开观测、多步跨回合微推演、首回合盾卫前顶挡箭诱射、零掉射速安全 1 格先移再射、2 格长柄防秒杀先移包围、平地纯近战首回合后退 2 格风筝、职责安全换位、前线热点召唤、智能脱困延后、安全导师回气破锁及多阵营专项反制）。
- 提供 22 项内置模块 MSU 开关与 4 条分地形大地图视野滑块，可按需调整玩法规则、界面工具与战役模块。

本仓库包含四个本地合集的源码与构建工具：

| 合集 | 内容 |
| --- | --- |
| `zz_local_integration.zip` | 亡灵主宰起源及跨模组联动 |
| `zz_local_rules.zip` | 本地玩法规则，包括背景专属特技 |
| `zz_local_campaign.zip` | 战役与内容模组，包括攻城内容 |
| `zz_local_interface.zip` | 界面与工具模组 |

本合集基于 GOG 版《战场兄弟》1.5.2.3、Reforged 0.9.3 和 Modern Hooks（现代钩子）0.7.0 开发；其他前置依赖见 [Readme.txt](Readme.txt)。现有的 `Readme.txt` 描述的是单独的预构建发行包，其安装说明和所含文件不代表本源码仓库的内容。

## 发行版本

V2.1.0 预构建完整分发包同步发布于本仓库的 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，希望大家能点一个 GitHub star），详细说明见 [Readme.txt](Readme.txt)。分发包内置 `bb-launcher-gog.exe` 补丁启动器、`zdata_cn.zip` 汉化包以及开箱即用的 **Gen 87 Plan B 独立 AI 后端（`plan_b_ai\` + 一键脚本 `启动战场兄弟_含AI后端.bat`）**。预构建整合包及其第三方前置依赖不直接存放在源码树内，统一通过 Releases 随最近更新发布。完整更新记录、环境要求与安装步骤请查阅 `Readme.txt`。

## 自动战斗 AI：Plan A（Gen 82–87）与 Gen 87 Plan B 使用说明

**全起源通用**：自动战斗 AI（内置 Plan A 与 Gen 87 Plan B 均适用）**不限于「亡灵主宰」起源**，游玩任意**原版起源**、**Reforged（重铸）起源**或其他扩展起源（重建战团、农民起义军、角斗士、孤狼、达库尔、德鲁伊、剑宗等）均同样可以直接使用。

| 模式 | 所在位置与依赖 | 启动方式 | 特点与适用人群 |
| --- | --- | --- | --- |
| **内置 Plan A（Gen 82–87）** | 已打入 `data\zz_local_rules.zip`（纯 Squirrel，零外部进程） | 直接双击 `bb-launcher-gog.exe` | 晋级活人战术底座（`G82LivingTactics = true`）+ 冻结五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步 + 公开观测集火黑板 + Gen 86.1–87 开局/迷雾记忆/高地/编队亡灵与枪墙协同（联机禁用 R1 平地自动后退/离线首帧单次锁存、全链路打通 `ObsEnemies` 敌人记忆表至 `HoldLine`/`HoldingHighGroundDef`/`FALLBACK_REAR`/高地回拢与 `shouldSuppressEngageRanged`、`isFormationUndead` 为荒坟守卫/尸妖王及技能召唤骷髅/僵尸同步高地守坡与迷雾破守跟进［尸体复活亡灵保持自由冲锋］、双端接敌后二排遮挡禁架矛、大部队破锁下山推进时导师按先锋近战质心全速跟进紧贴阵线后方 2–3 格、方向无关 `StallBroken`、Plan B `±6/±5` 地形窗与 `minFoeDist <= 10` 覆盖）+ 联机/离线开关解耦（`bgpSmartFrontline` 开启即启用智能前线与联机 Plan B，`bgpMicroRollout` 仅控制后端离线时的内置微推演；离线 `stepMax ~1.8 ms`） |
| **Gen 87 Plan B 独立后端** | 原生 `plan_b_server.exe`（`16 MiB` 栈容）+ `onnxruntime.dll` + `gen87_afterstate.onnx` / `gen87_afterstate_head.bin` + `enemy_bc_v3.bin`（独立二进制**免装 Python / Rust / PyTorch**） | 双击根目录 `启动战场兄弟_含AI后端.bat`（或直接运行 `plan_b_server.exe --port 18765`） | Gen 87 `K=32` 24 核 Rust IS-MCTS（`[SkillSlot; 16]` + `[BagWeaponSlot; 2]` + 逐角色 `mvC` + 沼泽 `terrain.swamp` 动态 `×0.75`/`÷0.75` + 围攻 `hasBStab/hasLR/surrB/surrD` + 重铸独狼 `perk.lone_wolf` 动态 `×1.15`/`÷1.15` + `perk.rf_en_garde` 接战势反击同步 + 4 格战旗光环 + 纯 CPU 56 维 `EBC2` `enemy_bc_v3.bin`，Stage 2 A 类刹车保底席位 + Top-6 配对 CRN + `effective_phase_eb_g_open` 阶段软解耦门控、实机左下角实时运算 HUD［`bgpShowPlanBHud`］、`500/1000 ms` 动态预算（前端 `1500 ms` 超时）、默认关闭只读 `--dump-live-diff`、`164/164` Rust 单测全过）+ `10.0M` `G87H` 双头反对称真实后继网络（`B=64 P50=3.196 ms` TRT FP16，真甲 `dev96` `87.50% (84/96, CD=3.078)`，一次性真甲 `blind300_gen87` `77.00% (231/300, CD=4.474, 最弱起源 LoneWolf 70.0% [+10.0 pp vs G86], 较 Plan A +33.33 pp / -4.083 CD)`，单场 `435 ms` `90.62% / Max=443.1 ms / AvgSims=1,325.5`，真机 24 场 `19/24 (79.17%)`［活人 `15/20` + 亡灵 `4/4`］、`3,312/3,312` 命中、`0` 超时、`0` 模组/AI 报错）；支持 **TensorRT FP16 / CUDA / CPU** 自动降级，中途关闭后端零延迟无感退回 Plan A |

- **验证 Plan B 已生效**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true`、`"engine": "gen87_rust_4090_afterstate_10m"`、`"enemy_bc_loaded": true`、`"protocol_version": "gen88.audit44.v1"`、`"hard_cap_ms": 1000`、`"ranker_ready": true` 即可（`"ep"` 显示当前执行的后端 `TensorrtExecutionProvider(FP16)` / `CUDAExecutionProvider` / `CPUExecutionProvider`）。
- **开发者自行编译与遥测模式**：
  - 自行编译零依赖独立服务端：在 `tools/headless_bb_rs` 下执行 `cargo build --release --no-default-features --bin plan_b_server`（生成 `target/release/plan_b_server.exe`）；
  - Python 遥测采集与评测模式：安装 `numpy / numba / torch / onnxruntime-gpu / maturin`，在 `tools/headless_bb_rs` 执行 `maturin develop --release`，再于仓库根目录运行 `python -m tools.headless_bb.rollout_server --port 18765 --dump-telemetry-dir tools/headless_bb/data/live_telemetry`。

## 源码目录

- `integration/`、`rules/`、`campaign/`、`interface/`：维护中的模组模块与联动（含 `rules/perks/mod_bg_unique_perks/autopilot/` 下的模块化自动战斗子脚本）。
- `patches/`：构建时应用的补丁。
- `art/`：美术素材与参考资料。
- `tools/`：AI 基准诊断脚本、`headless_bb/` 无头战术推演与 RTX 4090 排序网络框架（含 `policies/`、`ml/ranker_net.py`、`plan_b_policy.py`、`rollout_server.py`），以及 `headless_bb_rs/` Rust（PyO3/maturin）24 核 Belief-State IS-MCTS 与程序化战场生成引擎。
- `manifest.json`：来源压缩包名称、校验值、文件冲突、模块与输出合集。
- `build.py`、`deploy.py`：构建和本地部署工具。

## 构建

需要 Python 3.11 或更高版本。构建还需要 `manifest.json` 中列出的原始来源 ZIP 压缩包，且 SHA-256（安全哈希算法）校验值须与清单一致。相对于本仓库的上一级目录，这些压缩包应位于：

```text
data_removed_mods/整合前_20261120/packages/
```

**这些来源压缩包和游戏前置依赖不包含在本仓库中。** 脚本要求仓库目录与 `data_removed_mods` 位于同一父目录下；仅克隆仓库无法完整重建合集。准备好所需输入后，执行：

```bash
python build.py audit --profile modular
python build.py build --profile modular
python build.py verify --profile modular
```

构建结果写入 `dist/modular/`。`deploy.py` 面向原本的本地游戏目录结构，会修改已安装的游戏文件；在其他环境使用前，请先检查脚本，并备份存档和已有模组。

## 许可证与第三方内容

版权持有人有权授权的原创内容采用 [MIT 许可证](LICENSE)。本合集还包含第三方模组及其修改内容，仍受各自作者的条款约束。详见 [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) 和 `manifest.json`；各第三方组件的再分发及重新授权许可尚未逐一核实。

《战场兄弟》和 Reforged 归各自权利人所有。本项目为非官方粉丝作品。
