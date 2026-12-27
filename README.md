# SSQ热安装（KernelSU 模块）

本模块由声声柒开发，模块 ID 为 `hot_install_helper`。它在 KernelSU 安装或更新模块后尝试热应用变更。是否需要重启取决于模块的挂载、注入和启动阶段。

## 液态玻璃 WebUI · 2026 年 12 月 27 日

**WebUI 设计与实现 · KongBai白**

UI 灵感来自酷安@鱼楠的充电模块界面（[相关项目](https://github.com/aichiyunan/Xiaomi-charge-boost)）。本次独立编写界面布局、样式和交互，未引入该项目的源码、图标或图片。

基于 [SSQ-HotInstall v2.8.3](https://github.com/qiqi66013-spec/SSQ-HotInstall/tree/645a072184b00ec21f2e96c73ace36459327a018) 重新编写了 `webroot/` 界面，新增玻璃渲染器及其许可说明。保留上游模块 ID、版本、脚本、元模块包和更新渠道。整体遵循 GPL-3.0-only，许可全文见 [LICENSE](LICENSE)。折射着色器使用的第三方代码和许可见下文。

直接用 KernelSU 管理器刷入模块 ZIP。它会覆盖同 ID 的安装，请事先导出需要保留的快照。若管理器提示待重启，请按提示重启，之后重新进入 WebUI。官方安装包或官方自动更新可能覆盖定制界面。

## v2.8.1 更新

- 修复 WebUI `page` 在 `update.result` 后缺少换行，导致「热重载元模块 / LSPosed」状态误显示为“未安装且安装包缺失 / 未检测到”、已安装元模块时仍可点安装并提示“已存在其他元模块”的问题。
- 已安装 meta-overlayfs 等待重启时，界面显示“热重载元模块：已安装，等待重启生效”，安装按钮禁用；重复调用安装返回 `installed_pending`。

## v2.8 更新

- **内置热重载元模块**：随模块附带官方 meta-overlayfs v1.3.1；设置页可一键安装，重启一次让元模块接管挂载后，含 `system/`、`vendor/` 等分区文件的模块热应用时会自动同步到 `/data/adb/metamodule/mnt/<模块ID>/` 并执行 `metamount.sh` 重新挂载，无需整机重启；设置页同时提供「重新挂载分区」。
- **LSPosed 模块热安装**：热应用时自动扫描模块内包含 `assets/xposed_init` 的 APK 并执行 `pm install -r --user 0`；支持模块内 `lsp_targets.conf`、`module.prop` 的 `lsp_targets` 或设置页「LSPosed 热重载目标应用」配置，自动 `am force-stop` 目标应用、等待 2 秒并重新打开，新进程加载 LSPosed 模块，不重启整机。
- **Zygote 联动**：自动重启 Zygote 后等待 PackageManager 恢复，再重开目标应用；系统级作用域（system_server/SystemUI）仍需 Zygote 软重启。
- **UI 重新排版**：「全部重新生效」移到顶部热安装状态卡；「模块与快照」移到下方快捷区；设置页新增「热重载与 LSPosed」区（元模块状态/安装/重新挂载、LSPosed 状态与目标应用配置）。
- **其他**：保留 v2.7 的旧模块/残留清理、WebUI 单次 page 调用与渲染缓存、锁冲突 busy 重试、回滚目标快照保护、服务校验退出码原子写入、开机多待验证项兜底等修复；版本号 2.8。

## v2.7 更新

- 清理旧模块备份并限制 `trash` 留存（默认 1 小时 / 最多 8 个 / 256MB 上限），启动、每 30 分钟与每次热应用后自动清理；自动清理已卸载模块的快照、属性记录、跳过/验证状态、临时文件与旧错误日志。
- WebUI 首页 6 次串行脚本调用合并为 1 次 `page` 调用，增加渲染缓存，仅在页面重新可见时刷新；移除无引用 CSS、背景模糊动画与控件毛玻璃，删除约 72 个无用样式规则，页面更流畅。
- 守护进程改用 `/proc/uptime` 与 shell `-nt` 计时，减少轮询 fork；空闲轮询改为 2 秒，热应用约 2～4 秒生效。
- 修复热应用锁冲突被误计失败并加入跳过列表的问题；锁冲突现在返回 `busy` 并自动重试。
- 修复回滚时 `pre-rollback` 快照触发清理可能删掉回滚目标快照、服务校验退出码竞态可能误回滚、开机兜底只处理最后一条待验证变更、强制重启 Zygote 不生效、含 `.` 的模块 ID 清记录误删、热卸载残留快照等问题。
- 更新包增加路径安全校验与符号链接拒绝；导出不再保留重复源文件；卸载时清理整个辅助目录。

## v2.6 更新

- **守护进程省电优化**：空闲轮询由每秒一次改为自适应休眠（空闲 4 秒一次；检测到待应用更新/卸载后立即切回 1 秒一次），仍保持安装结束后数秒内自动热应用。
- **减少无效唤醒与 fork**：正常开机且没有验证任务时，不再每秒执行 `boot_tick` / `verify_tick` / `install_running` / `refresh_status`；状态文件空闲约 32 秒刷新一次，有事时即时刷新。
- **保留全部功能**：自动热应用、热卸载、开机超时回滚、服务启动验证回滚、快照、跳过列表、关键模块保护与手动应用按钮均保留。
- 自动模式关闭（`no_auto`）时同样按低功耗节奏休眠，不再每 2 秒刷新状态。

## v2.5 更新

- **WebUI 改为 SSQ 普通版 5.9.5 同款界面**：顶部状态、热安装状态卡、待生效模块卡、快捷卡与设置弹窗；完整保留背景图片、卡片/按钮/开关颜色、透明度、模糊、悬浮强度与「自动跟随系统模式」。
- **新增「版本自动更新」开关**：开启后每次打开 WebUI 自动检查 GitHub 最新版，发现新版本自动下载、校验、原子替换模块文件并重启守护进程；设置里同时提供「检查更新」按钮与当前更新状态。开关状态保存在 `/data/adb/modules/hot_install_helper/auto_update`。
- **修复服务启动检查误判**：改为记录 `service.sh` 的退出码与运行状态。退出码 0 视为成功，非 0 立即回滚；脚本持续运行视为已启动；不再仅凭进程路径匹配，因此 SSQ小窗热更新后不会再被误判超时而自动回滚。旧版本进程也不会被误判成新服务已启动。
- **验证记录跨重启自动丢弃**：验证文件带 `boot_id`，上次开机残留的验证记录不会在重启后触发回滚。
- **锁与进程管理修复**：全部重新生效与热应用共用热安装锁；停止守护不再删除热应用正在使用的锁；`reload.lock` 异常残留会自动清理；PID 文件只由对应进程清理，停止/重启前校验 daemon.sh 命令行。
- **其他修复**：WebUI 显示的版本号统一读取 `module.prop`（修复 v2.4 仍显示 v2.3）；快照对比输出真实文件大小并区分「内容变化」与「大小变化」；热回滚/热卸载含 `system/` 等分区文件的模块后会重新执行元模块挂载；多个模块定义同一个 `system.prop` 键时，回滚/卸载会把值切换为仍在启用的其他模块的值。
- 修复历史版本 `storage` 命令总占用解析错误导致快照占用总显示 0 KB 的问题。

## 怎么用

1. 在 KernelSU 管理器里刷入本版模块 ZIP。
   - 新版 KernelSU（支持热安装）会直接生效；
   - 旧版 KernelSU 请重启一次，或到 模块 → SSQ热安装 → 「操作」点一下启动守护进程。
2. 之后照常安装别的模块。对支持热应用的变更，先等待守护进程处理。
   - 守护进程发现 `/data/adb/modules_update/<模块>` 后，等安装结束约 2～4 秒自动应用；
   - 也可以到 模块 → SSQ热安装 → 「操作」点一下立即应用；
   - 也可以打开本模块的 WebUI 查看待生效列表、日志，并点「立即应用」。
3. 应用到什么程度：
   - 可在运行时尝试应用的内容包括模块文件、WebUI、action.sh、`sepolicy.rule`、`post-fs-data.sh`、`post-mount.sh`、`system.prop`、`service.sh`、`boot-completed.sh`。
   - `system/`、`vendor/` 等分区文件：检测到 meta-overlayfs 时会自动重跑元模块挂载；没有元模块则仍需重启。创建空文件
     `/data/adb/modules/hot_install_helper/no_mount_system` 可关闭自动重挂载。
   - 涉及 `preinit/`、`initrc/`、内核或开机早期的变更通常需要整机重启。LSPosed 应用级作用域通常要重开目标应用。Zygisk 或系统级注入可能需要重启 Zygote，部分模块仍需要整机重启。重启 Zygote 会中断应用，请先保存工作。
   - 更新模块时，新版本删掉的 `system.prop` 属性会还原成首次写入前的原始值。

## 神仙救砖（v1.9）

- 连续 3 次开机没有正常完成（`sys.boot_completed` 超时或上次开机未完成就再次重启）时，自动禁用所有非白名单模块并通知重启；白名单默认保留 SSQ（`tgproxy`）和热安装自身。
- 救砖永远不会禁用元模块（如 meta-overlayfs），并使用更可靠的安装进程检测，避免影响 KernelSU 安装其他模块；旧版本误禁用元模块时会被自动恢复。
- 可在 `/data/adb/hot_install_helper/rescue_whitelist` 每行追加一个模块 ID 加入白名单。
- WebUI 新增「神仙救砖」分区：
  - 「一键救砖」：立刻禁用所有非白名单模块（手动触发，适合开不了机或怀疑模块冲突时）。
  - 「恢复救砖禁用」：恢复上一次救砖时被热安装禁用的模块。
  - 「重置失败计数」：清零连续开机失败次数。
- 触发阈值可通过 `/data/adb/hot_install_helper/config` 里的 `RESCUE_FAIL_LIMIT=3` 调整；白名单也可通过 `RESCUE_WHITELIST="tgproxy hot_install_helper"` 配置。
- 注意：如果系统卡在 KernelSU 启动模块之前的阶段，任何模块脚本都无法运行，仍需要 recovery 或手动禁用模块处理。

## 全部重新生效（v1.8）

- WebUI「状态与操作」里新增「全部重新生效」按钮：一键重新加载所有已启用模块的 `sepolicy.rule`、`system.prop`，重跑 `post-mount.sh`、`service.sh`、`boot-completed.sh`，并在有分区文件时重新执行 meta-overlayfs 挂载。
- v2.1 起改为后台执行并显示进度，不会阻塞 WebUI；「同时重启 Zygote」改为可勾选选项，默认不勾选。
- 点击时可选择是否同时重启 Zygote，让 Zygisk / LSPosed 等注入类模块重新加载（重启 Zygote 会让所有应用界面闪一下，不是整机重启）。
- `preinit/`、`initrc/`、内核模块、修改开机早期流程的模块仍需要真正重启。
- 热安装自身、元模块、已禁用或待卸载的模块会自动跳过。

## 免重启热卸载（v1.7）

- 在 KernelSU 管理器里卸载模块（管理器会在模块目录写入 `remove` 标记）后，热安装守护进程会自动执行 `uninstall.sh` 并删除模块目录，不用重启；模块管理页刷新后该模块不再显示。
- v2.0 起也可以在热安装 WebUI 的模块卡片里直接点「热卸载」，确认后立即卸载该模块。
- 手动点击本模块的「操作」按钮也会立即处理待卸载模块，并输出「卸载完成」提示。
- 元模块、热安装自身、正在被 KernelSU 安装流程处理的模块仍会跳过并提示重启。
- **热卸载会删除该模块的快照，包括锁定项。** 如需保留，请在卸载前导出，并将归档另存到模块目录之外。

## 安全功能（v1.4 新增）

- **更新前自动快照**：热应用前把旧模块目录（含 `module.prop`、`sepolicy.rule`、`system.prop` 等）完整保存，记录版本、时间、大小和 SHA-256 校验和。
- **一键回滚**：WebUI 列出每个模块的历史快照，选择任意一版即可恢复；恢复后会自动重新加载 `sepolicy.rule`、`system.prop` 并重跑该模块的 `service.sh`。回滚前会再给当前版本做一份 `pre-rollback` 快照。回滚时可勾选「删除新版本新增的文件」，彻底回到快照状态；也可以取消勾选，保留新版本新增的文件。
- **冲突与重复检查**：快照会记录该模块写过的 `system.prop` 键和 `system/` 等分区文件路径；回滚前若发现与其他已安装模块的属性键或文件路径冲突/重复，会在确认框和日志里提示。
- **一键回到干净状态**：WebUI 提供「清空全部快照记录」按钮，可一次清空所有模块的快照（包括已加锁的），确认两次后执行。
- **保留策略**：每个模块默认保留最近 3 版，所有快照总大小超过 200 MB 时自动清理最旧版本。快照可手动「加锁」，加锁的永远不会被自动清理。
- **失败自动回滚**：热应用出现目录/结构错误时立即还原上一版；带 `service.sh` 的模块在设定时间（默认 120 秒）内服务没有启动，会自动回滚上一版（没有快照则禁用该模块）。
- **开机失败兜底**：每次开机记录待验证的变更，开机后 `sys.boot_completed` 超时（默认 180 秒）仍未出现，就回滚最近变更的模块并通知重启；开机成功则记录一份「上次成功启动的模块清单」。
- **关键模块保护**：默认白名单 `tgproxy`（SSQ）和 `hot_install_helper`（热安装自身），它们永远不会被自动回滚，手动回滚必须在 WebUI 里确认。快照黑名单里的模块不会自动快照（手动快照仍可用）。
- **快照对比**：选择同一模块的两个快照，对比 `module.prop` 版本以及文件新增、删除和大小变化。
- **导出与导入**：支持导出单个快照、单个模块的全部快照或全部快照；导出文件同步放到 WebUI 的下载入口，导入支持 WebUI 选择文件（分块上传）。
- **日志与存储**：失败时保存错误日志（最多 20 份）；显示每个模块快照占用空间，支持按模块或全部清理未加锁快照；支持手动创建快照和给快照打标签。

## WebUI

在 KernelSU 管理器内进入「模块 → SSQ 热安装 → WebUI」。

- **监控** 顶部的两列状态和八个指标均可点按。待生效数量已排除跳过项。点按右上角的刷新按钮更新数据，点按「热安装」旁的「运行日志」查看记录。
- **快照** 可切换快照数量和存储占用曲线，选取 7 天、14 天、30 天或自选日期区间。按创建时间统计当前仍保留且关联到已安装模块的快照。点按或拖动曲线可筛选对应模块，再点按同一位置取消。列表支持搜索名称、模块 ID 和筛选锁定状态。「归档管理」提供分块导入、导出与清理。
- **模块详情** 支持手动创建、选择两份快照对比文件、热卸载和管理跳过项。点按一份快照即可标记、加锁、解锁、单独导出或回滚。回滚前会显示冲突和是否保留新增文件的选项。请仅导入自己信任的归档。
- **热安装配置** 控制守护进程、自动应用、Zygote 重启、元模块、LSPosed 目标应用、跳过列表及救砖恢复。重启 Zygote 会中断应用界面，请提前保存工作。
- **设置** 提供浅色、深色和跟随系统三种模式，可直接调整布局、玻璃、背景和动态取色。下方保留前台刷新、版本更新、诊断和帮助。

### 液态玻璃和自选图片

- 默认开启液态玻璃，背景为系统明暗模式对应的纯色。安装包不附带预设主题图片。旧版内置背景会回到纯色，同一 WebView 存储中的自选照片可以继续使用。
- 进入「设置 → 自定义背景 → 相册选图」或「浏览文件」选择本地图片。可调遮罩、模糊、缩放和位置。关闭背景开关会保留图片，「移除图片」会删除本地副本。「动态取色」从图像中提取颜色。
- 在「显示效果」中调节边缘折射、轮廓高光、色散、玻璃模糊度以及卡片和底栏不透明度。按住底栏可横向拖动切页。可切换「柔光玻璃」，关闭两种玻璃即可使用标准界面。修改外观无需重启。
- 图片经缩放和压缩后保存在当前 WebView 的本地存储中。渲染和取色都在本地完成。清理管理器数据可能移除这些偏好。页面使用本地 HTML、CSS、JavaScript 和 SVG，无需额外构建。管理操作需要 KernelSU WebUI 接口。

### 渲染实现与第三方许可

`webroot/optics.js` 的圆角距离计算、边缘折射、色散采样和方向高光改编自 [AndroidLiquidGlass / Backdrop](https://github.com/Kyant0/AndroidLiquidGlass/tree/28df770f7a7b4e5aec58b3a27e4e242c72739625) 中的 [Shaders.kt](https://github.com/Kyant0/AndroidLiquidGlass/blob/28df770f7a7b4e5aec58b3a27e4e242c72739625/backdrop/src/commonMain/kotlin/com/kyant/backdrop/internal/Shaders.kt) 和 [Lens.kt](https://github.com/Kyant0/AndroidLiquidGlass/blob/28df770f7a7b4e5aec58b3a27e4e242c72739625/backdrop/src/commonMain/kotlin/com/kyant/backdrop/effects/Lens.kt)。Copyright 2025 Kyant。相关部分保留 [Apache License 2.0](LICENSE-Kyant-Apache-2.0.txt)。

2026 年 12 月 27 日将其着色算法适配到 WebGL 1。卡片按视口坐标取样自选背景，结合两种模糊程度、边缘七次分色采样和触摸高光。文字及按钮单独绘制，保持清晰。底栏和弹窗通过 SVG 位移滤镜处理下方内容。WebGL 不可用时，图片折射回退至 SVG。具体效果取决于设备的 WebView 对 WebGL、SVG 滤镜和 `backdrop-filter` 的支持。

## 开关与配置

可以在 `/data/adb/hot_install_helper/config` 中覆盖默认值（可选）：

```sh
SNAP_KEEP=3                  # 每个模块保留最近几版
SNAP_MAX_MB=200              # 所有快照总大小上限（MB）
SERVICE_TIMEOUT=120          # 模块服务启动检查超时（秒）
BOOT_TIMEOUT=180             # 开机 boot_completed 超时（秒）
CRITICAL_MODULES="tgproxy hot_install_helper"   # 永不自动回滚的关键模块
SNAPSHOT_BLACKLIST=""        # 不自动快照的模块（空格分隔）
```

其他开关也可以手动建文件：

- 关闭自动模式（保留「操作」按钮和 WebUI）：`/data/adb/modules/hot_install_helper/no_auto`
- 开启自动重启 Zygote：`/data/adb/modules/hot_install_helper/auto_zygote`
- 关闭 system/ 分区自动重挂载：`/data/adb/modules/hot_install_helper/no_mount_system`
- 开启版本自动更新：`/data/adb/modules/hot_install_helper/auto_update`（也可在 WebUI 设置里切换）
- 排除某个模块：`/data/adb/hot_install_helper/skip/<模块ID>`
- 不自动快照某个模块：把模块 ID 追加到 `/data/adb/hot_install_helper/snapshot_blacklist`
- 日志：`/data/adb/hot_install_helper/hot_apply.log`
- 快照：`/data/adb/hot_install_helper/snapshots/`
- 错误日志：`/data/adb/hot_install_helper/errors/`

## 说明

- 元模块（如 meta-overlayfs）不能热安装，会被自动跳过，请重启。
- 更新一个带常驻进程的模块时，旧进程不会被自动停止（与 KernelSU 官方热安装的限制相同），必要时手动重启 zygote / 对应服务。
- 更新失败连续 3 次的模块会被自动加入 skip 列表，避免反复刷日志；处理后删掉 skip 文件即可。
- 自动清理 7 天前挪走的旧模块目录（`/data/adb/hot_install_helper/trash/`）。
- 服务启动检查（v2.5 起）通过 `service.sh` 的退出码与运行状态判断：退出码 0 视为成功，非 0 立即回滚；脚本持续运行视为已启动；脚本异常消失且超过 `SERVICE_TIMEOUT` 才回滚。不再依赖进程路径匹配，避免 SSQ小窗等模块被误回滚。
- 版本自动更新在打开 WebUI 时由后台任务检查并安装（来源：`qiqi66013-spec/SSQ-HotInstall` 的 GitHub Release）；更新后需重新打开 WebUI 以加载新界面。
- 开机兜底依赖本模块在 late_start 阶段能启动守护进程；如果开机卡在更早阶段，系统不会运行任何模块脚本，需通过 recovery 或禁用模块处理。
- 应用成功/失败会通过系统通知提示；守护进程启动时会把 busybox、ksud、命名空间、元模块等自检信息写入日志。
- 导出 zip 依赖 busybox 的 `zip` applet，若设备上的 busybox 不含 `zip` 会自动改用 `.tar.gz`，导入同时支持两种格式。
