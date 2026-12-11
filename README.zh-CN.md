# 亡灵主宰起源与重铸扩展

[English](README.md)

当前源码对应早期开发版本 V2.0.0（2026-12-10 更新），包含亡灵主宰 2.0.0、背景专属特技 1.6.20、死灵 × 配件兄弟 1.6.5、配件兄弟 × 潘多拉兼容补丁 1.2.6 以及自动战斗 AI Gen 86 正式版。

这是一个围绕《战场兄弟》（Battle Brothers）亡灵主宰起源及 Reforged（重铸）扩展制作的模组合集。玩家扮演一位重建战团的死灵法师，招募常驻亡灵，体验分支成长、原创事件、技能、美术和战役机制。

## 玩法特色

- 在勇士与天灾两条路线中作出选择，各自拥有不同的亡灵成长方式和资源机制；常驻亡灵升阶为勇士路线专属。
- 征召并培养常驻亡灵，含常驻灵体「无根幽魂」（物理抗性、可握武器禁穿护甲与副手、10 项专属特质与联动头衔、7 层「幽冥本能」特技组、勇士路线 6 分支升阶、**7 类幽灵独立纯灵体形象与低→中→高阶华丽阶梯，每类配备 10 款头部 × 5 款无甲无袍纯灵雾/魂火/光翼/星云躯干变体［共 105 部件 / 350 组合］**、**阵亡直接化雾消散不留尸骸且不可复活**及亡灵全员免疫「赤身裸体」）、**常驻亡灵升阶后取消升级属性减半（恢复全额常规与天赋星成长）**、**全四系（含远程骷髅系）统一升阶退级与当前级经验比例保留规则**（默认扣 `6` 级，3 级防腐师扣 `4` 级）、**方案 A 3 秒可跳过常驻亡灵升阶动画**（实时旧/新立绘剪影闪烁蜕变 + 手绘旋转骨灰法阵 `pale_promo_sigil.png` + 分系/分阶配色魂火粒子与冲击波 + 同步音效 + 点击/`Esc`/空格即时跳过）、全常驻亡灵统一 **80 / 90 / 100** 决心阶梯（复活尸体僵尸固定 **80** 决心）与全系属性平衡校准、按潘多拉体系重做的 5 名专属随从（6 级 3 阶经验制、行尸/骷髅/灵体分系强化、V2.0.0 柔化缩放与防遮挡 `free_slot z-index:20` 及掘墓人首领即时+兜底经验升级修复）、全量 **318 款自定义亡灵躯干 `*_injured` 受伤覆盖层**（`pale_undead_injured.brush`）、全野外营地按红装概率独立掉锁链/魂玉/封魂灵匣与战后自动弹窗（「遗址古藏」「营地密藏」「两把军铲」）、一阶非血族锁魂者属性加强（`+10 HP / +8 近战 / +5 近防`）、复活 45% 血与生前剩余护甲、导师消耗防腐尸骸续召僵尸/骷髅降至 `2` 点、千魂法杖衰弱术 4 AP、默认升阶尸骸消耗 12、以及暗黑融合近战武器触及距离词条（`−1` 至 `+3`）。
- 迎战宿敌阵营**「净世圣教军」（`PaleCrusaders`）**并攻克唯一传奇总部**「净世圣廷」**：默认仅在亡灵主宰战役立誓后激活（MSU「圣教军扩展」可自定义开关与强度），按战役天数与恶名分 6 档（`150–500` 资源）派出讨伐巡逻队；包含 11 类专属兵种（含传奇首领大审判官·奥勒留与护教圣骑士冠军）、专属战术地块 `pale_holy_fire`（灼烧亡灵并压制不死再生）、12 项圣教军专属技能、10 件传奇/具名武器盾甲（带亡灵禁穿与古堡亵渎转化机制）、4 项新吞魂特质，以及 **100 天后触发的终局野心「报仇雪恨」（`avenge_sanctum`）**（攻陷净世圣廷奖励 500 声望、3000 皇冠、2 金锭/2 魂玉/2 锁魂链、储量上限与现值 +15、渎圣重铸费用减半、全军对圣教军伤 +10% 且受神圣伤害 −15%）。
- 探索原创事件、9 项专属野心、油画事件横幅与技能图标及战役机制，包括建立亡灵古堡与 **79 张** `2560×1440`（2K）叙事油画载入图（覆盖亡灵主宰全场景、全起源通用达库尔营地/野外教徒、圣教军野外讨伐与净世圣廷进退战）。
- 稳定性与跨模组修复：修复 Reforged 0.9.3 霜灵神殿坏掉落与 EIMO 智能拾取 `null` 战利品导致的战后卡结算界面；修复多罐子与俘虏招募后 `PlaceInFormation == 255` 导致的名册点击无反应（含既有存档自愈）；修复黑金字塔野兽/吸血鬼冠军进战降级问题，并为黑金字塔恐狼冠军（`04/05`）与木乃伊冠军（`08–13`）补齐复活/驱役/锁魂映射及 23 条目专属亡灵贴图（`bgp_necro_bp_champions.brush`）与 4 套专属复活/宠物封装类。
- 野兽与亡灵宠物平衡（V1.6.0+）：野生野兽宠物与亡灵宠物默认生命上限相比模板降低 40%，且经「驯服」或「驱役亡灵」获得的新宠物均随机附带 1 处永久伤（支持在 MSU 设置「配件兄弟 → 驯兽」中开关 `PetTamePermanentInjury`，默认开启；独立红字展示，100% 兼容旧档；可在「亡者的营地」消耗 8 点防腐尸骸移除永久伤；商店战犬、炼金战狼/恐惧战狼、白灵及锁链单位不变）。
- 使用整合包改进后的自动战斗（**Gen 86 真实护甲 × 经验贝叶斯自主决策 RTX 4090 架构**：4 轮真甲自举训练［`EI-1 → EI-4`，模型融合 `gen86_soup55 = 0.55*EI-1 + 0.45*EI-4`］产出的 `10.0M` 双头反对称真实后继网络 `HexAfterstateNetGen84(F_ENT=54)` TensorRT FP16 引擎［`gen86_afterstate.pt` / `gen86_afterstate.onnx` / `gen86_afterstate_head.bin`，5 生态 GPU 精确反对称 `0.00e+00`，`B=64 P50=4.168 ms`，`B=128 P50=5.718 ms`，PyTorch FP32 vs TRT FP16 `max_val_err=0.00052`］，纯 CPU 16 候选敌方行为克隆 v2 `enemy_bc_v2.bin`［`6,860 B`，`MAX_EBC_CANDS=16`，Holdout NLL `0.9363` vs v1 `0.9624`，Top-1 `62.55%`（较手写 `+20.73 pp`），Top-3 `92.58%`，单核吞吐开销 `11.21% < 15%`］，Top-6 配对公共随机数 Paired-CRN + 经验贝叶斯收缩门控 `EB(z=0.75, tie=0.50, min_adv=0.50)`［`DEFAULT_ENABLE_FAST_SCREEN = false`，将有效覆写率从 `~5.9%` 提升至 `20.8%–27.3%` 并抑制赢家诅咒］，12 线程并发评测 `eval_battles_batch_rs`［`4.15×` 提速，`37/37` Rust 单测全过］，以及 7 项 P0–P2 实机/Rust 物理与体验根治修复［`tq` 继承修复使真机 `nonempty_tq` 从 `0%` 升至 `99.12%`、`HOLD_PASS` `kind=57`、枪墙 `2..=4` 格约束（`0` 次 5–6 格空架矛）、`slot_ap_fat` 统一、纯近战 `HoldLine` + `0-AP` 孤身贴脸封禁（`0` 次违规）、`planb_stow_offhand` `WeaponToEquip` + 单回合防循环守卫、顶层 `AfterHooks` 重铸 `TimeUnit.Virtual` 调度/传送参数防泄漏守卫，以及**联机 Plan B 与 `bgpMicroRollout` 彻底解耦**——只要 `ServerOnline && bgpSmartFrontline` 即启用联机 Plan B，`bgpMicroRollout` 仅控离线 Squirrel 微推演］；真甲 `dev96_gen86` 录得 `88.54% (85/96, CD=3.236, TO=0)`［较冻结 G85 `+8.33 pp / -1.283 CD`］；冻结后严格一次性零重叠真甲盲测 `blind300_gen86` 录得 `78.00% (234/300, CD=4.375, 最弱起源 76.0% [+8.0 pp 下限])`［较 Plan A `+32.00 pp / -47.3% CD`，较冻结 G85 永久阵亡 `-17.0%`］；纯强攻 `Pure Aggro dev96` `83.33% (80/96, 较 G85 +4 胜 / -1.211 CD)`；主客公平镜像 `21 胜 2 平 13 负 (61.1%, 场均存活 4.28 vs 1.78)`；单场串行 `435 ms` 延迟 `P50=280.4 ms / P95=440.4 ms / Max=446.6 ms <= 500 ms`；跨 6 起源 `24+1` 真机实测在线完赛 `24/24`、总自然胜 `18/24 (75.0%)`［5 活人起源在 `micro=0` 下 `14/20` + 亡灵主宰 `4/4`，`3,207/3,207 = 100.0%` HTTP 命中、`0` 超时、`0` 模组/AI 报错；离线 Plan A `1/1`，`stepMax=3.468 ms`；19 ZIP 纯净主菜单冒烟 `0` 报错］，且 `3,183` 实机帧 `enemy_bc_v2.bin` 双向 Live-Replay Diff 录得落点精确命中 `55.1% (+1.8 pp)`、平均格差 `0.90 (-0.05)`、特技错位 `135 (-1)`），配合纯 Squirrel Plan A 正式底座（`G82LivingTactics = true`，支持严格零迷雾越界公开观测、多步跨回合微推演、首回合盾卫前顶挡箭诱射、零掉射速安全 1 格先移再射、2 格长柄防秒杀先移包围、平地纯近战首回合后退 2 格风筝、职责安全换位、前线热点召唤、智能脱困延后、安全导师回气破锁及多阵营专项反制）。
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

V2.0.0 预构建完整分发包同步发布于本仓库的 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，希望大家能点一个 GitHub star），详细说明见 [Readme.txt](Readme.txt)。分发包内置 `bb-launcher-gog.exe` 补丁启动器、`zdata_cn.zip` 汉化包以及开箱即用的 **Gen 86 Plan B 独立 AI 后端（`plan_b_ai\` + 一键脚本 `启动战场兄弟_含AI后端.bat`）**。预构建整合包及其第三方前置依赖不直接存放在源码树内，统一通过 Releases 随最近更新发布。完整更新记录、环境要求与安装步骤请查阅 `Readme.txt`。

## 自动战斗 AI：Plan A（Gen 82–86）与 Gen 86 Plan B 使用说明

**全起源通用**：自动战斗 AI（内置 Plan A 与 Gen 86 Plan B 均适用）**不限于「亡灵主宰」起源**，游玩任意**原版起源**、**Reforged（重铸）起源**或其他扩展起源（重建战团、农民起义军、角斗士、孤狼、达库尔、德鲁伊、剑宗等）均同样可以直接使用。

| 模式 | 所在位置与依赖 | 启动方式 | 特点与适用人群 |
| --- | --- | --- | --- |
| **内置 Plan A（Gen 82–86.3）** | 已打入 `data\zz_local_rules.zip`（纯 Squirrel，零外部进程） | 直接双击 `bb-launcher-gog.exe` | 晋级活人战术底座（`G82LivingTactics = true`）+ 冻结五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步 + 公开观测集火黑板 + Gen 86.1–86.3 开局/迷雾记忆/高地与导师随队协同热修（联机禁用 R1 平地自动后退/离线首帧单次锁存、全链路打通 `ObsEnemies` 敌人记忆表至 `HoldLine`/`HoldingHighGroundDef`/`FALLBACK_REAR`/高地回拢与 `shouldSuppressEngageRanged` 封堵导师脱视野孤身前冲与越过前排、全员登顶 `L1` 时高地基准绑定敌方/记忆敌方最低高程、迷雾蹲营超时全队协同破锁、大部队破锁下山推进时导师按先锋近战质心全速跟进紧贴阵线后方 2–3 格［明视野与迷雾同步生效］、方向无关 `StallBroken`、Plan B `±6/±5` 地形窗与 `minFoeDist <= 10` 覆盖、双端导师与高地防线锁）+ 联机/离线开关解耦（`bgpSmartFrontline` 开启即启用智能前线与联机 Plan B，`bgpMicroRollout` 仅控制后端离线时的内置微推演；离线 `stepMax ~3.5 ms`） |
| **Gen 86 Plan B 独立后端** | 原生 `plan_b_server.exe` + `onnxruntime.dll` + `gen86_afterstate.onnx` / `gen86_afterstate_head.bin` + `enemy_bc_v2.bin`（独立二进制**免装 Python / Rust / PyTorch**） | 双击根目录 `启动战场兄弟_含AI后端.bat`（或直接运行 `plan_b_server.exe --port 18765`） | Gen 86 `K=32` 24 核 Rust IS-MCTS（`[SkillSlot; 8]` 实机技能槽直传 + 4 格战旗光环 + 纯 CPU 16 候选敌方行为克隆 `enemy_bc_v2.bin`，Top-6 配对 CRN + 经验贝叶斯门控 `EB(z=0.75, tie=0.50, min_adv=0.50)`，`DEFAULT_ENABLE_FAST_SCREEN = false`，`435/780 ms` 动态预算、默认关闭只读 `--dump-live-diff` 审计开关）+ `10.0M` 真甲融合 `gen86_soup55` 双头反对称真实后继网络（`B=64 P50=4.168 ms` TRT FP16，真甲 `dev96_gen86` `88.54% (85/96, CD=3.236)`，一次性真甲 `blind300_gen86` `78.00% (234/300, CD=4.375, 最弱起源 76.0%, 较 Plan A +32.00 pp / -47.3% CD)`，主客公平镜像 `21W-2D-13L (61.1%)`，真机 24 场 `18/24`［活人 `14/20` + 亡灵 `4/4`］、`3,207/3,207` 命中、`0` 超时、`0` 脚本报错）；支持 **TensorRT FP16 / CUDA / CPU** 自动降级，中途关闭后端零延迟无感退回 Plan A |

- **验证 Plan B 已生效**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true`、`"engine": "gen86_rust_4090_afterstate_10m"`、`"enemy_bc_loaded": true`、`"protocol_version": "gen85.skillslot8_ebc.v1"`、`"ranker_ready": true` 即可（`"ep"` 显示当前执行的后端 `TensorrtExecutionProvider(FP16)` / `CUDAExecutionProvider` / `CPUExecutionProvider`）。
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
