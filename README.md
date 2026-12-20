# SSQ热安装（KernelSU 模块）

安装一个模块，之后在 KernelSU 管理器里新装/更新的模块**不用重启**就能生效。当前版本 **v2.5**，模块 ID：`hot_install_helper`，作者：声声柒。v2.5 将 WebUI 更换为 SSQ 普通版 5.9.5 同款界面，并修复服务检查、锁竞态等问题。

## v2.5 更新

- **WebUI 改为 SSQ 普通版 5.9.5 同款界面**：顶部状态、热安装状态卡、待生效模块卡、快捷卡与设置弹窗；完整保留背景图片、卡片/按钮/开关颜色、透明度、模糊、悬浮强度与「自动跟随系统模式」。
- **新增「版本自动更新」开关**：开启后每次打开 WebUI 自动检查 GitHub 最新版，发现新版本自动下载、校验、原子替换模块文件并重启守护进程；设置里同时提供「检查更新」按钮与当前更新状态。开关状态保存在 `/data/adb/modules/hot_install_helper/auto_update`。
- **修复服务启动检查误判**：改为记录 `service.sh` 的退出码与运行状态。退出码 0 视为成功，非 0 立即回滚；脚本持续运行视为已启动；不再仅凭进程路径匹配，因此 SSQ小窗热更新后不会再被误判超时而自动回滚。旧版本进程也不会被误判成新服务已启动。
- **验证记录跨重启自动丢弃**：验证文件带 `boot_id`，上次开机残留的验证记录不会在重启后触发回滚。
- **锁与进程管理修复**：全部重新生效与热应用共用热安装锁；停止守护不再删除热应用正在使用的锁；`reload.lock` 异常残留会自动清理；PID 文件只由对应进程清理，停止/重启前校验 daemon.sh 命令行。
- **其他修复**：WebUI 显示的版本号统一读取 `module.prop`（修复 v2.4 仍显示 v2.3）；快照对比输出真实文件大小并区分「内容变化」与「大小变化」；热回滚/热卸载含 `system/` 等分区文件的模块后会重新执行元模块挂载；多个模块定义同一个 `system.prop` 键时，回滚/卸载会把值切换为仍在启用的其他模块的值。
- 修复历史版本 `storage` 命令总占用解析错误导致快照占用总显示 0 KB 的问题。

## 怎么用

1. 在 KernelSU 管理器里刷入 `SSQ-hotinstall-v2.5.zip`。
   - 新版 KernelSU（支持热安装）会直接生效；
   - 旧版 KernelSU 请重启一次，或到 模块 → SSQ热安装 → 「操作」点一下启动守护进程。
2. 之后照常安装别的模块，**不要点重启**：
   - 守护进程发现 `/data/adb/modules_update/<模块>` 后，等安装结束约 2 秒自动应用；
   - 也可以到 模块 → SSQ热安装 → 「操作」点一下立即应用；
   - 也可以打开本模块的 WebUI 查看待生效列表、日志，并点「立即应用」。
3. 应用到什么程度：
   - 立即生效：模块文件、WebUI、action.sh、`sepolicy.rule`、`post-fs-data.sh`、`post-mount.sh`、`system.prop`、`service.sh`、`boot-completed.sh`。
   - `system/`、`vendor/` 等分区文件：检测到 meta-overlayfs 时会自动重跑元模块挂载；没有元模块则仍需重启。创建空文件
     `/data/adb/modules/hot_install_helper/no_mount_system` 可关闭自动重挂载。
   - `preinit/`、`initrc/`、以及需要注入 zygote 的模块（Zygisk、LSPosed 一类）：默认仍需重启；在 WebUI 打开
     「自动重启 Zygote」后，应用这类模块时会自动执行 `setprop ctl.restart zygote`（会重启所有应用界面，不是整机重启）。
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
- 卸载前会自动生成一份「卸载前」快照，误删可在 WebUI 里回滚。

## WebUI 布局（v1.6）

- 顶部为「状态与操作」折叠区，默认展开；其余功能分区可点击标题折叠/展开：待生效模块、跳过列表、快照与回滚、导入与导出、错误日志、最近日志。
- 快照区里的每个模块收纳为卡片，只显示名称、版本、快照数、占用空间；点开卡片才显示快照列表与操作按钮。
- 底部固定两个入口：「加入频道」打开 Telegram 频道（t.me/SSQDL，优先用 tg:// 深链）；「版本更新」打开官网 https://qiqi66013-spec.github.io/ClickFloat/。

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

KernelSU 管理器 → 模块 → SSQ热安装 → WebUI，可以：

WebUI 采用 SSQ 普通版 5.9.5 同款界面，可以：

- 查看守护进程状态、待生效模块数、版本、开机状态、服务检查数
- 一键「立即应用」、启动/停止守护进程
- 开关「自动模式」「自动重启 Zygote」「版本自动更新」与「自动跟随系统模式」
- 手动「检查更新」并查看更新状态
- 查看待生效模块，单独排除/恢复某个模块（跳过列表）
- 管理快照：手动快照、回滚（可选是否删除新增文件）、冲突提示、加锁/解锁、标签、删除、对比、导出、清理、清空全部快照
- 导入/导出快照、查看错误日志、查看和清空主日志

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

## 外观：自动跟随系统模式（v2.4）

- 外观卡片里新增「自动跟随系统模式」开关：开启后界面随系统的深色 / 浅色模式自动切换配色（内置浅色、深色两套配色，系统切换时页面立即跟着变）。
- 开启时忽略自定义的背景颜色 / 背景图 / 卡片颜色；关闭后恢复使用下面自定义的颜色设置。
- 开关状态保存在 localStorage 的 `ssqFollowSystem`，下次打开自动恢复。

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
