# 亡灵主宰起源与重铸扩展

[English](README.md)

当前源码对应早期开发版本 V1.8.0（2026-12-06 更新），包含亡灵主宰 1.8.0、背景专属特技 1.6.20、死灵 × 配件兄弟 1.6.5、配件兄弟 × 潘多拉兼容补丁 1.2.6 以及自动战斗 AI Gen 82 正式版。

这是一个围绕《战场兄弟》（Battle Brothers）亡灵主宰起源及 Reforged（重铸）扩展制作的模组合集。玩家扮演一位重建战团的死灵法师，招募常驻亡灵，体验分支成长、原创事件、技能、美术和战役机制。

## 玩法特色

- 在勇士与天灾两条路线中作出选择，各自拥有不同的亡灵成长方式和资源机制；常驻亡灵升阶为勇士路线专属。
- 征召并培养常驻亡灵，含 V1.8.0 新增常驻灵体「无根幽魂」（物理抗性、可握武器禁穿护甲与副手、10 项专属特质与联动头衔、7 层「幽冥本能」特技组、勇士路线 6 分支升阶、高清晰朝右灵体与女妖贴图及亡灵全员免疫「赤身裸体」）、按潘多拉体系重做的 5 名专属随从（6 级 3 阶经验制、行尸/骷髅/灵体分系强化）、全野外营地按红装概率独立掉锁链/魂玉/封魂灵匣与战后自动弹窗（「遗址古藏」「营地密藏」「两把军铲」）、一阶非血族锁魂者属性加强（`+10 HP / +8 近战 / +5 近防`）、复活 45% 血与生前剩余护甲、千魂法杖衰弱术 4 AP、默认升阶尸骸消耗 12、以及暗黑融合近战武器触及距离词条（`−1` 至 `+3`）。
- 探索原创事件、野心、美术、技能及战役机制，包括建立亡灵古堡。
- 各起源攻打达库尔崛起营地或遭遇野外教徒时，进战和返回大地图分别显示对应的油画载入图（现行共 75 张 2K 载入图）。
- 野兽与亡灵宠物平衡（V1.6.0+）：野生野兽宠物与亡灵宠物默认生命上限相比模板降低 40%，且经「驯服」或「驱役亡灵」获得的新宠物均随机附带 1 处永久伤（支持在 MSU 设置「配件兄弟 → 驯兽」中开关 `PetTamePermanentInjury`，默认开启；独立红字展示，100% 兼容旧档；可在「亡者的营地」消耗 8 点防腐尸骸移除永久伤；商店战犬、炼金战狼/恐惧战狼、白灵及锁链单位不变）。
- 使用整合包改进后的自动战斗（Gen 82 Adaptive-Margin `K=24` RTX 4090 架构：`8.87M` 单轨 `1B` 真实后继网络 `HexAfterstateNetGen82(d=320, H=8, L=6, ff=1280)` TensorRT FP16 零分配并行 Pinned Direct Pack 引擎［`gen82_afterstate_9m.pt` / `gen82_afterstate_9m.onnx` / `gen82_afterstate_head.bin`，`N=32 B=64 P50=2.65 ms`、`N=64 B=64 P50=3.65 ms`、`N=64 B=128 P50=7.05 ms <= 8.5 ms`，全 5 类生态 GPU 精确反对称 `0.00e+00`，纯 34R 无偏 `CRN64 ValMAE=0.1361`、`PairAUC=65.46% / SNR=69.26%`、`1B-vs-2B MAE=0.0048 <= 0.006`、PyTorch-vs-TRT `max_val_err=0.000078`、FoW `4/4 PASS`］，升级根节点 `K=24` / 子节点 `K=6..8` 候选池、防折返二动复搜、6 维回合协同公开特征与公开观测集火黑板、铁人对称奖励 `Q_sym`（`±145 / 130 / 30 / 25`）、移除 `2.5× / 2.75×` 硬编码倍率的通用 `Adaptive Margin` 门控（`leaf_mode=4 / H=5 / blend=0.25`）、`500 ms` 放宽实机预算档（`435 ms` Rust 搜索 + 简单步 `160–260 ms` 早停 + `750 ms` HTTP 超时）、完整 V1.8.0 + Reforged 0.9.3 三端规则同步（`53/53` Rust 探针全过，含无根幽魂及 6 分支升阶）、异步非阻塞真机遥测落盘 `--dump-telemetry-dir` 与保护集 MD5 隔离、一键单 GPU 启动器 `启动战场兄弟_含AI后端.bat`、晋级后纯 Squirrel Plan A Gen 82 正式底座［`G82LivingTactics = true` + 五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步］与真机实接 CoherentGT HTTP/1.1 `plan_b_server.exe` / `rollout_server.py` 协处理器［离线门禁：Holdout 162 `57.41%→59.88% (+4.09, TrackA_Pale 56.25%→62.50% [+8.94], TrackB_Living 54.00%→66.00% [+15.11])`、Track D 72 `44.44%→45.83% (+1.59)`、Mirror_HO 10 `60.0%/61.39 (+10.87 vs G75)` 且对 G82A `70.0%/71.65`、500ms 压测 `Max=472.1 ms <= 500 ms / AvgSims=1,664.8 / maxD=8`；严格 ONE-SHOT 三方案 `Blind82` 68 场（`seed_base=19101`，与 Gen 65..81 零重叠）：`B82_ALL_68` `61.0%→68.4% (+8.92 vs G82A, +14/-9)`、`B82_All_PvE62` `61.3%→71.0% (+11.57 vs G82A, +13/-7)`、`B82_Scourge_Pale` `50.0%→77.8% (+32.69, +6/-1, t=+1.96)`、`B82_Pale_All42` `54.8%→66.7% (+13.74)`、`B82_Living_All20` `75.0%→80.0% (+6.99, GladElite12 100% [+31.29])`；`12+1` 场全生态实机终验在线 `8/12 (66.7%)` 胜（含未见 `19101` 苍白 `2/2` 全胜、幽魂 `V180_Ghost_Test` `2/2` 零死全胜、独立野兽 `2/2` 全胜、未见 `19101` 公平镜像 `1/2` 且 `mismatches=0` 净生还 `+0.50`），服务器 `1,530` 次决策 `0` 超时、本地模组 `0` 脚本错误、`P50=325.6 ms / Max=486.9 ms <= 500 ms`、离线回退 `planB=0 / stepMax=4.263 ms`］），支持严格零迷雾越界公开观测、多步跨回合微推演、首回合盾卫前顶挡箭诱射、零掉射速安全 1 格先移再射、2 格长柄防秒杀先移包围、平地纯近战首回合后退 2 格风筝、职责安全换位、前线热点召唤、智能脱困延后、安全导师回气破锁及多阵营专项反制。
- 修复大地图可见的野兽/吸血鬼冠军（蛇、蜘蛛、吸血鬼、狂暴恐狼、3 阶食尸鬼、林德蠕龙）进战降级为普通怪的问题（已移除黑金字塔 200 天门槛与同场堆叠降级门槛）。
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

V1.8.0 预构建完整分发包同步发布于本仓库的 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，希望大家能点一个 GitHub star），详细说明见 [Readme.txt](Readme.txt)。推荐使用需启动器版（附带启动器、`zdata_cn.zip` 以及开箱即用的 **Gen 81 Plan B 独立 AI 后端 `plan_b_ai\` + `启动战场兄弟_含AI后端.bat`**）。预构建整合包及其第三方前置依赖不直接存放在源码树内，统一通过 Releases 随最近更新发布。V1.7.0 → V1.8.0 完整更新记录、环境要求与安装步骤请查阅 `Readme.txt`。

## 自动战斗 AI：Plan A（Gen 82）与 Gen 82 Plan B 使用说明

**全起源通用**：自动战斗 AI（内置 Plan A 与 Gen 82 Plan B 均适用）**不限于「亡灵主宰」起源**，游玩任意**原版起源**、**Reforged（重铸）起源**或其他扩展起源（纯活人战团、农团、角斗士、孤狼、达库尔、德鲁伊、剑宗等）均同样可以直接使用。

*（注：2026-12-05 已发布的 `V1.8.0` 预构建分发包内嵌的是 Gen 81 权重；从当前源码树构建部署即启用 Gen 82 正式版 Plan A 与 Plan B。）*

| 模式 | 所在位置与依赖 | 启动方式 | 特点与适用人群 |
| --- | --- | --- | --- |
| **内置 Plan A（Gen 82）** | 已打入 `data\zz_local_rules.zip`（纯 Squirrel，零外部进程） | 直接双击 `bb-launcher-gog.exe` | 晋级 Gen 82 活人战术底座（`G82LivingTactics = true`）+ 冻结五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步 + 公开观测集火黑板 |
| **Gen 82 Plan B 独立后端** | 原生 `plan_b_server.exe` + `onnxruntime.dll` + `gen82_afterstate_9m.onnx` / `gen82_afterstate_head.bin`（独立二进制**免装 Python / Rust / PyTorch**） | 双击根目录 `启动战场兄弟_含AI后端.bat`（或直接运行 `plan_b_server.exe --port 18765`） | 完整 Gen 82 `K=24` 24 核 Rust IS-MCTS（`maxD=8`，`500 ms` 实机预算档 + `160–260 ms` 简单步早停）+ `8.87M` 真实后继网络 + 通用 `Adaptive Margin`；支持 **TensorRT FP16 / CUDA / CPU** 自动降级，中途关闭后端零延迟无感退回 Plan A |

- **验证 Plan B 已生效**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true`、`"engine": "gen82_rust_4090_afterstate_9m"`、`"hard_cap_ms": 500`、`"ranker_ready": true` 即可（`"ep"` 显示当前执行的后端 `TensorrtExecutionProvider(FP16)` / `CUDAExecutionProvider` / `CPUExecutionProvider`）。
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
