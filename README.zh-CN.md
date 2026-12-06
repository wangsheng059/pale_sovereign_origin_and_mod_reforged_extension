# 亡灵主宰起源与重铸扩展

[English](README.md)

当前源码对应早期开发版本 V1.8.0（2026-12-05），包含亡灵主宰 1.8.0、背景专属特技 1.6.20、死灵 × 配件兄弟 1.6.5、配件兄弟 × 潘多拉兼容补丁 1.2.6 以及自动战斗 AI Gen 81 正式版。

这是一个围绕《战场兄弟》（Battle Brothers）亡灵主宰起源及 Reforged（重铸）扩展制作的模组合集。玩家扮演一位重建战团的死灵法师，招募常驻亡灵，体验分支成长、原创事件、技能、美术和战役机制。

## 玩法特色

- 在勇士与天灾两条路线中作出选择，各自拥有不同的亡灵成长方式和资源机制；常驻亡灵升阶为勇士路线专属。
- 征召并培养常驻亡灵，含 V1.8.0 新增常驻灵体「无根幽魂」（物理抗性、可握武器禁穿护甲与副手、10 项专属特质与联动头衔、7 层「幽冥本能」特技组、勇士路线 6 分支升阶、高清晰朝右灵体与女妖贴图及亡灵全员免疫「赤身裸体」）、按潘多拉体系重做的 5 名专属随从（6 级 3 阶经验制、行尸/骷髅/灵体分系强化）、全野外营地按红装概率独立掉锁链/魂玉/封魂灵匣与战后自动弹窗（「遗址古藏」「营地密藏」「两把军铲」）、一阶非血族锁魂者属性加强（`+10 HP / +8 近战 / +5 近防`）、复活 45% 血与生前剩余护甲、千魂法杖衰弱术 4 AP、默认升阶尸骸消耗 12、以及暗黑融合近战武器触及距离词条（`−1` 至 `+3`）。
- 探索原创事件、野心、美术、技能及战役机制，包括建立亡灵古堡。
- 各起源攻打达库尔崛起营地或遭遇野外教徒时，进战和返回大地图分别显示对应的油画载入图（现行共 75 张 2K 载入图）。
- 野兽与亡灵宠物平衡（V1.6.0+）：野生野兽宠物与亡灵宠物默认生命上限相比模板降低 40%，且经「驯服」或「驱役亡灵」获得的新宠物均随机附带 1 处永久伤（支持在 MSU 设置「配件兄弟 → 驯兽」中开关 `PetTamePermanentInjury`，默认开启；独立红字展示，100% 兼容旧档；可在「亡者的营地」消耗 8 点防腐尸骸移除永久伤；商店战犬、炼金战狼/恐惧战狼、白灵及锁链单位不变）。
- 使用整合包改进后的自动战斗（Gen 81 Value-Leaf 截断搜索 RTX 4090 架构：`~4.15M` 单轨 `1B` 真实后继网络 `HexAfterstateNetGen79(d=256, H=8, L=4, ff=1024)` TensorRT FP16 零分配并行 Pinned Direct Pack 引擎［`gen81_afterstate_4m.pt` / `gen81_afterstate_4m.onnx` / `gen81_afterstate_head.bin`，`N=32 B=64 P50=1.15 ms`、`N=64 B=64 P50=2.47 ms`，GPU 精确反对称 `0.00e+00`，无偏软最大价值 `CRN64 ValMAE=0.1442`（较 Gen 80 降 `38.6%`）、`1B-vs-2B MAE=0.0069`、`PyVal4=52.66%`、FoW `4/4 PASS`］，接入真正 `leaf_mode=5 / H=8` Value Head 搜索叶、`ParentLosCache`、`N>32` 单波收敛、完整 `2026-12-05` 16 项 Reforged 0.9.3 / MV / 亡灵主宰三端规则复核修复（`27/27` 探针全过）、严格零和归一化对称终局奖励 `Q_sym`、异步非阻塞真机遥测落盘 `--dump-telemetry-dir` 与保护集 MD5 隔离、一键单 GPU 启动器 `启动战场兄弟_含AI后端.bat`、冻结 Plan A 纯 Squirrel 底座［五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步］与真机实接 CoherentGT HTTP/1.1 `tools/headless_bb/rollout_server.py` 协处理器［7 门验收：Holdout 162 `50.62%→53.70% (+4.55)`、Track D 72 `+0.38`、Mirror_HO 10 `60.0%/60.08 (+9.56)`、390ms 压测 `Max=340.4 ms <= 380 ms / AvgSims=1,443.0 / maxD=6`；ONE-SHOT 双方案 `Blind81` 62 场 `B81_Pale_All36` `50.0%→66.7% (+20.54, +7/-1, z=+2.12, t=+2.15)` 且 `Scourge_Pale +3/-0`、`B81_All_PvE56` `58.9%→66.1% (+9.17)`、`B81_ALL_62` `59.7%→64.5%`、`Ov%=9.26%`、`Max=169.5 ms`；10+1 全生态实机在线 `8/10 (80.0%)` 胜（含未见 `18101` 公平 19v19/20v20 镜像 `2/2` 且 `mismatches=0`、独立野兽 `2/2`），服务器 `926/926` 全命中、`0` 超时、`0` 报错、`P50=224.8 ms / Max=303.9 ms`、离线回退 `planB=0 / stepMax=4.488 ms`］），支持严格零迷雾越界公开观测、多步跨回合微推演、首回合盾卫前顶挡箭诱射、零掉射速安全 1 格先移再射、2 格长柄防秒杀先移包围、平地纯近战首回合后退 2 格风筝、职责安全换位、前线热点召唤、智能脱困延后、安全导师回气破锁及多阵营专项反制。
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

## 自动战斗 AI：Plan A 与 Gen 81 Plan B 使用说明

**全起源通用**：自动战斗 AI（内置 Plan A 与随包 Gen 81 Plan B 均适用）**不限于「亡灵主宰」起源**，游玩任意**原版起源**、**Reforged（重铸）起源**或其他扩展起源（纯活人战团、农团、角斗士、孤狼、达库尔、德鲁伊、剑宗等）均同样可以直接使用。

V1.8.0 分发包**同时包含**以下两种自动战斗模式，玩家可按喜好自由切换：

| 模式 | 所在位置与依赖 | 启动方式 | 特点与适用人群 |
| --- | --- | --- | --- |
| **内置 Plan A** | 已打入 `data\zz_local_rules.zip`（纯 Squirrel，零外部进程） | 直接双击 `bb-launcher-gog.exe` | 冻结五门全过 Gen 75 底座 + `G78ShieldBashUnban` + `rf_second_wind` 同步 + 跨回合微推演，轻快稳健 |
| **随包 Gen 81 Plan B 独立后端** | 已打入 V1.8.0 分发包 `plan_b_ai\`（原生 `plan_b_server.exe` + `onnxruntime.dll` + Gen 81 权重，**免装 Python / Rust / PyTorch**） | 把 `plan_b_ai\` 与 `启动战场兄弟_含AI后端.bat` 复制到游戏根目录后，直接双击 `启动战场兄弟_含AI后端.bat` | 完整 Gen 81 Value-Leaf（`leaf_mode=5 / H=8`）24 核 Rust IS-MCTS + 4.15M 真实后继网络；本机有 NVIDIA CUDA 13 + TensorRT 10 时自动提速为 **TensorRT FP16**，普通电脑自动无缝走随包 **CPU 推理**（38 人 19v19 大战实测 ~161 ms），退出游戏自动回收，中途关闭后端零延迟无感退回 Plan A |

- **验证 Plan B 已生效**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true`、`"engine": "gen81_rust_4090_afterstate_4m"`、`"ranker_ready": true` 即可（`"ep"` 显示当前执行的后端 `TensorrtExecutionProvider(FP16)` / `CUDAExecutionProvider` / `CPUExecutionProvider`）。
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
