#!/system/bin/sh
# 把 /data/adb/modules_update 中待生效的模块立即应用。
# 用法：
#   hot_apply.sh            应用全部待生效模块（“操作”按钮 / WebUI 用）
#   hot_apply.sh <模块ID>   只应用指定模块（守护进程用，可一次传多个）

BASE=${0%/*}
. "$BASE/common.sh"

# 让脚本里的挂载操作落在 init 的挂载命名空间（与 KernelSU 自带热安装一致）。
# 守护进程本来就运行在该命名空间，因此会带上 HOT_APPLY_IN_INIT_NS=1 跳过这一步。
if [ "$HOT_APPLY_IN_INIT_NS" != "1" ] && [ -x /system/bin/nsenter ]; then
    if /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
        HOT_APPLY_IN_INIT_NS=1
        export HOT_APPLY_IN_INIT_NS
        exec /system/bin/nsenter -t 1 -m -- "$BB" sh "$0" "$@"
    fi
fi

rotate_log
rescue_repair_metamodule

# 加锁：hot_apply 与 reload_worker 共用 $LOCK_DIR，避免并发写模块目录或重跑脚本
if ! lock_acquire; then
    say "另一个热安装任务正在运行，稍后再试"
    for _bid in "$@"; do
        valid_id "$_bid" && printf 'busy' > "$STATE_DIR/$_bid.result" 2>/dev/null
    done
    exit 1
fi
trap 'lock_release' EXIT

FAILED=0
APPLIED=0
REMOVED=0
NEED_ZYGOTE=0
LSP_TARGETS=""
LSP_INSTALLED=0

apply_one() {
    _id=$1
    _staged="$UPDATE_DIR/$_id"
    _live="$MODULES_DIR/$_id"

    rm -f "$STATE_DIR/$_id.result" 2>/dev/null

    case "$_id" in
        ''|*[!A-Za-z0-9._-]*|.*)
            say "跳过无效模块目录：$_id"
            printf 'skip' > "$STATE_DIR/$_id.result"
            return 0
            ;;
    esac

    # 管理器卸载模块会写 remove 标记：不用重启，直接热卸载
    if [ -f "$_live/remove" ] || [ -f "$_staged/remove" ]; then
        hot_uninstall_module "$_id"
        _rurc=$?
        [ "$(cat "$STATE_DIR/$_id.result" 2>/dev/null)" = "ok" ] && REMOVED=$((REMOVED + 1))
        return $_rurc
    fi

    if [ ! -d "$_staged" ]; then
        printf 'skip' > "$STATE_DIR/$_id.result" 2>/dev/null
        return 0
    fi

    if [ "$_id" = "$MODULE_ID" ]; then
        say "跳过自身：$_id"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ -f "$_staged/.ksu_hot_install" ]; then
        say "跳过 $_id：KernelSU 将自行热安装"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ -f "$SKIP_DIR/$_id" ]; then
        say "跳过 $_id：在跳过列表中"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ ! -f "$_staged/module.prop" ]; then
        say "跳过 $_id：缺少 module.prop"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if is_metamodule_dir "$_staged"; then
        say "跳过 $_id：元模块只能重启生效"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    _had_disable=0
    [ -f "$_live/disable" ] && _had_disable=1

    _has_partition=0
    for _p in system vendor product system_ext odm oem; do
        [ -d "$_staged/$_p" ] && _has_partition=1
    done

    # 更新前自动快照旧版本（黑名单内的模块自动跳过）
    _prev_snap=""
    if [ -d "$_live" ]; then
        _prev_snap=$(snapshot_create "$_id" "$_live" "" 1 "auto" 2>/dev/null)
        if [ -n "$_prev_snap" ]; then
            say "  更新前快照：$_prev_snap"
        fi
    fi
    _pkg_version=$(module_prop_val "$_staged" version)

    say "应用模块：$_id"

    # 旧版本先挪走（不立即删除，正在运行的进程/挂载可能还在引用它）
    _old=""
    if [ -d "$_live" ]; then
        _old="$TRASH_DIR/$_id.$(date +%s).$$"
        if ! mv "$_live" "$_old" 2>/dev/null; then
            say "  ! 无法移走旧版本，跳过 $_id"
            record_error "$_id" "无法移走旧版本，更新中止"
            printf 'fail' > "$STATE_DIR/$_id.result"
            FAILED=$((FAILED + 1))
            return 1
        fi
    fi

    if ! mv "$_staged" "$_live" 2>/dev/null; then
        say "  ! 替换模块目录失败，自动还原上一版"
        [ -n "$_old" ] && mv "$_old" "$_live" 2>/dev/null
        record_error "$_id" "替换模块目录失败，已还原上一版"
        notify "模块 $_id 应用失败，已还原上一版"
        printf 'fail' > "$STATE_DIR/$_id.result"
        FAILED=$((FAILED + 1))
        return 1
    fi

    rm -f "$_live/update" "$_live/.ksu_hot_install" 2>/dev/null

    # 结构校验：新版本缺少 module.prop 视为失败，立即自动还原上一版
    if [ ! -f "$_live/module.prop" ]; then
        say "  ! 新版本缺少 module.prop，自动还原上一版"
        rm -rf "$_live" 2>/dev/null
        [ -n "$_old" ] && mv "$_old" "$_live" 2>/dev/null
        record_error "$_id" "新版本缺少 module.prop，已自动还原上一版"
        notify "模块 $_id 应用失败，已还原上一版"
        printf 'fail' > "$STATE_DIR/$_id.result"
        FAILED=$((FAILED + 1))
        return 1
    fi

    # 旧版处于禁用状态时保持禁用（与 KernelSU 更新逻辑一致）
    if [ "$_had_disable" = "1" ]; then
        : > "$_live/disable"
        say "  旧版本为禁用状态，新版本保持禁用"
        rm -f "$STATE_DIR/$_id.fail" "$SKIP_DIR/$_id" 2>/dev/null
        printf 'ok' > "$STATE_DIR/$_id.result"
        APPLIED=$((APPLIED + 1))
        return 0
    fi

    # 1. SELinux 规则（只增不减，重启后自动清理旧规则）
    if [ -f "$_live/sepolicy.rule" ]; then
        say "  加载 sepolicy.rule"
        "$KSUD" sepolicy apply "$_live/sepolicy.rule" >>"$LOG_FILE" 2>&1 || \
            say "  ! sepolicy.rule 加载失败"
    fi

    # 2. post-fs-data 阶段
    run_module_stage "$_live" post-fs-data wait

    # 3. 还原新版本已删除的 system.prop，再加载新属性
    restore_removed_props "$_live" "$_id"
    load_props "$_live" "$_id"

    # 4. post-mount 阶段
    run_module_stage "$_live" post-mount wait

    # 5. 后台服务阶段（记录退出码供服务检查）
    rm -f "$STATE_DIR/$_id.svcrc" "$STATE_DIR/$_id.svcpid" 2>/dev/null
    run_module_stage "$_live" service bg "$STATE_DIR/$_id.svcrc" "$STATE_DIR/$_id.svcpid"

    # 6. boot-completed 阶段（系统已经启动完成，直接运行）
    run_module_stage "$_live" boot-completed bg

    # 6.5 LSPosed 模块 APK：自动安装，并记录需要强停/重开的目标应用
    lsp_install_module_apks "$_live" "$_id"

    # 7. 分区文件（system/vendor/...）自动通过元模块重挂载
    _meta_changed=0
    if metamodule_mounted && { [ -d "$METAMODULE_DIR/mnt/$_id" ] || [ "$_has_partition" = "1" ]; }; then
        if sync_meta_content "$_id" "$_live"; then
            _meta_changed=1
        fi
    fi
    if [ "$_has_partition" = "1" ]; then
        if [ -f "$NO_MOUNT_FILE" ]; then
            say "  含分区文件，已关闭自动重挂载（$NO_MOUNT_FILE），重启后生效"
        elif [ -f "$METAMODULE_DIR/metamount.sh" ]; then
            say "  含分区文件，自动重新执行元模块挂载"
            metamount_remount || say "  ! 元模块重新挂载失败，分区文件将在下次重启生效"
        else
            say "  注意：含 system/ 等分区文件，未检测到 meta-overlayfs，重启后生效"
        fi
    elif [ "$_meta_changed" = "1" ] && [ -f "$METAMODULE_DIR/metamount.sh" ]; then
        say "  清理旧分区内容，重新执行元模块挂载"
        metamount_remount || say "  ! 元模块重新挂载失败，分区文件将在下次重启生效"
    fi

    # 8. 是否需要注入 Zygote（Zygisk / LSPosed 一类）
    if is_zygote_module "$_live"; then
        NEED_ZYGOTE=1
        if [ -f "$AUTO_ZYGOTE_FILE" ]; then
            say "  需要 Zygote 注入：本批应用完成后自动重启 Zygote"
        else
            say "  注意：需要 Zygote 注入，重启或执行 setprop ctl.restart zygote 后生效（可在 WebUI 开启自动重启 Zygote）"
        fi
    fi

    # 清理该模块的失败计数
    rm -f "$STATE_DIR/$_id.fail" "$SKIP_DIR/$_id" 2>/dev/null
    printf 'ok' > "$STATE_DIR/$_id.result"
    APPLIED=$((APPLIED + 1))

    # 记录为“下次开机待验证变更”，供开机超时兜底回滚
    if [ -f "$PENDING_BOOT" ]; then
        # 同一模块只保留最近一条记录
        awk -v p="${_id}|" 'index($0, p) != 1' "$PENDING_BOOT" > "$PENDING_BOOT.tmp.$$" 2>/dev/null
        mv -f "$PENDING_BOOT.tmp.$$" "$PENDING_BOOT" 2>/dev/null
    fi
    printf '%s|%s\n' "$_id" "$_prev_snap" >> "$PENDING_BOOT" 2>/dev/null

    # 服务启动检查：带 service.sh 的模块在设定时间内没有启动就回滚/禁用
    arm_verify "$_id" "$_prev_snap"

    say "  ✓ $_id 已应用${_pkg_version:+（v$_pkg_version）}"
    return 0
}

# 参数：指定模块 ID 列表；无参数则处理全部
if [ "$#" -gt 0 ]; then
    for _id in "$@"; do
        apply_one "$_id" || true
    done
else
    say "=== 扫描待生效模块 ==="
    _any=0
    for _d in "$UPDATE_DIR"/*; do
        [ -d "$_d" ] || continue
        _any=1
        apply_one "${_d##*/}" || true
    done
    for _d in "$MODULES_DIR"/*; do
        [ -d "$_d" ] || continue
        [ -f "$_d/remove" ] || continue
        _any=1
        apply_one "${_d##*/}" || true
    done
    [ "$_any" = "0" ] && say "没有待生效的模块"
fi

# 本批里只要有一个模块需要 Zygote，且开关打开，就统一重启一次 Zygote
_zygote_restarted=0
if [ "$NEED_ZYGOTE" = "1" ] && [ -f "$AUTO_ZYGOTE_FILE" ]; then
    say "=== 自动重启 Zygote（应用界面会短暂重启） ==="
    notify "正在重启 Zygote，使注入类模块生效"
    if /system/bin/setprop ctl.restart zygote >>"$LOG_FILE" 2>&1 || \
       "$KSUD" resetprop ctl.restart zygote >>"$LOG_FILE" 2>&1; then
        _zygote_restarted=1
    else
        say "  ! 重启 Zygote 失败，请手动重启"
    fi
    sleep 1
fi

# LSPosed 目标应用：强停 → 等待 → 自动重开（必要时先等 Zygote 重启完成）
if [ -n "$LSP_TARGETS" ]; then
    if [ "$_zygote_restarted" = "1" ]; then
        say "=== 等待 Zygote 重启完成后重开 LSPosed 目标应用 ==="
        _lsp_wait=0
        while [ "$_lsp_wait" -lt 20 ]; do
            "$BB" sleep 1
            _lsp_wait=$((_lsp_wait + 1))
            cmd package list packages >/dev/null 2>&1 && break
        done
    fi
    say "=== LSPosed 热重载：强停并重新打开目标应用（不重启整机） ==="
    lsp_restart_targets
fi

cleanup_trash >/dev/null 2>&1 || true
refresh_status
if [ $((APPLIED + FAILED + REMOVED)) -gt 0 ]; then
    notify "热安装完成：成功 $APPLIED 个，卸载 $REMOVED 个，失败 $FAILED 个"
fi

say "=== 完成：成功 $APPLIED 个，卸载 $REMOVED 个，失败 $FAILED 个 ==="
[ "$FAILED" = "0" ]
