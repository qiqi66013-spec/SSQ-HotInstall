#!/system/bin/sh
# 守护进程：轮询 /data/adb/modules_update，安装结束后自动热应用。
# 关闭自动模式：创建 /data/adb/modules/hot_install_helper/no_auto 文件即可（无需重启）。

BASE=${0%/*}
. "$BASE/common.sh"

# 如果守护进程是从 WebUI/操作按钮拉起的，挂载命名空间可能不是 init 的；
# 先切到 init 挂载命名空间，否则 system/vendor 重挂载和元模块 metamount 会在错误命名空间执行。
_self_ns=$(readlink /proc/self/ns/mnt 2>/dev/null)
_init_ns=$(readlink /proc/1/ns/mnt 2>/dev/null)
if [ -n "$_self_ns" ] && [ -n "$_init_ns" ] && [ "$_self_ns" != "$_init_ns" ] && [ -x /system/bin/nsenter ]; then
    if /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
        exec /system/bin/nsenter -t 1 -m -- "$BB" sh "$0" "$@"
    fi
fi

# 防止重复启动（确认 PID 对应的是本模块 daemon.sh）
if [ -f "$PID_FILE" ]; then
    _old=$(cat "$PID_FILE" 2>/dev/null)
    if [ -n "$_old" ] && [ "$_old" != "$$" ] && kill -0 "$_old" 2>/dev/null; then
        _ocmd=$(tr '\0' ' ' < "/proc/$_old/cmdline" 2>/dev/null)
        case "$_ocmd" in
            *hot_install_helper/bin/daemon.sh*) exit 0 ;;
        esac
    fi
fi
echo $$ > "$PID_FILE"
_daemon_cleanup() {
    [ "$(cat "$PID_FILE" 2>/dev/null)" = "$$" ] && rm -f "$PID_FILE" 2>/dev/null
}
trap '_daemon_cleanup; exit 0' TERM INT

# 已确认在 init 挂载命名空间才跳过 hot_apply 的 nsenter；否则让 hot_apply 自己切过去
if [ -n "$_self_ns" ] && [ "$_self_ns" = "$_init_ns" ]; then
    HOT_APPLY_IN_INIT_NS=1
else
    HOT_APPLY_IN_INIT_NS=0
fi
export HOT_APPLY_IN_INIT_NS

say "热安装守护进程已启动（PID $$）"
rotate_log
selfcheck
rescue_repair_metamodule
cleanup_trash
boot_init
# 清理上次异常退出遗留的锁
lock_active >/dev/null 2>&1 || true
reload_lock_active >/dev/null 2>&1 || true
refresh_status

# 用 /proc/uptime + 启动时基准换算当前时间，避免每个 tick fork date
read -r _uptime0 _ < /proc/uptime 2>/dev/null
[ -n "${_uptime0:-}" ] || _uptime0=0
_epoch_base=$(( $(date +%s) - ${_uptime0%%.*} ))
_last_clean=$(date +%s)
_last_status=0
_tick=0

while true; do
    [ -f "$HELPER_DIR/stop" ] && break
    _tick=$((_tick + 1))
    _active=0
    _changed=0
    _boot_waiting=0
    _has_verify=0

    read -r _uptime_now _ < /proc/uptime 2>/dev/null
    if [ -n "${_uptime_now:-}" ]; then
        _now=$((_epoch_base + ${_uptime_now%%.*}))
    else
        _now=$(date +%s)
    fi

    # 开机兜底：只有 boot.state=waiting 时才检查
    if [ -f "$BOOT_STATE" ]; then
        while IFS='=' read -r _bk _bv; do
            if [ "$_bk" = state ] && [ "$_bv" = waiting ]; then
                _boot_waiting=1
                break
            fi
        done < "$BOOT_STATE"
    fi
    if [ "$_boot_waiting" = "1" ]; then
        boot_tick
        _active=1
        _changed=1
    fi

    # 只有确实存在服务启动验证任务时才执行 verify_tick
    for _vf in "$VERIFY_DIR"/*; do
        [ -f "$_vf" ] || continue
        _has_verify=1
        break
    done
    if [ "$_has_verify" = "1" ]; then
        verify_tick
        _active=1
        _changed=1
    fi

    if [ -f "$NO_AUTO_FILE" ]; then
        if [ "$_changed" = "1" ] || [ $((_tick - _last_status)) -ge 16 ]; then
            refresh_status
            _last_status=$_tick
        fi
        sleep 2
        continue
    fi

    # 无 fork 的目录探测判断是否有待处理更新/卸载
    _has_upd=0
    for _d in "$UPDATE_DIR"/*; do
        [ -d "$_d" ] || continue
        _has_upd=1
        break
    done
    _has_remove=0
    for _d in "$MODULES_DIR"/*; do
        [ -d "$_d" ] || continue
        [ -f "$_d/remove" ] || continue
        _has_remove=1
        break
    done

    if [ "$_has_upd" = "1" ] || [ "$_has_remove" = "1" ]; then
        if install_running; then
            rm -f "$STATE_DIR"/* 2>/dev/null
            refresh_status
            _last_status=$_tick
            sleep 1
            continue
        fi
        if lock_active >/dev/null 2>&1 || reload_lock_active >/dev/null 2>&1; then
            # 另一个热安装/重新生效任务正在跑：等待，避免重复执行和误计失败
            _active=1
            if [ $((_tick - _last_status)) -ge 16 ]; then
                refresh_status
                _last_status=$_tick
            fi
            sleep 1
            continue
        fi
    fi

    _ids=""
    _candidate=0
    if [ "$_has_upd" = "1" ]; then
        for _d in "$UPDATE_DIR"/*; do
            [ -d "$_d" ] || continue
            _id=${_d##*/}
            valid_id "$_id" || continue

            # 已被自身流程/用户排除的模块不在守护进程里反复尝试
            [ "$_id" = "$MODULE_ID" ] && continue
            [ -f "$_d/.ksu_hot_install" ] && continue
            [ -f "$SKIP_DIR/$_id" ] && continue
            [ -f "$_d/module.prop" ] || continue
            is_metamodule_dir "$_d" && continue
            _candidate=1

            _stamp="$STATE_DIR/$_id"
            if [ ! -f "$_stamp" ]; then
                # 首次发现，记录时间，等待安装彻底结束
                echo "$_now" > "$_stamp"
                continue
            fi

            _seen=$(cat "$_stamp" 2>/dev/null)
            case "$_seen" in
                ''|*[!0-9]*) _seen=$_now; echo "$_now" > "$_stamp" ;;
            esac
            # 目录还在被写入（mtime 有变化）就重新计时；-nt 使用 shell 内建，不再 fork stat
            if [ "$_d" -nt "$_stamp" ]; then
                echo "$_now" > "$_stamp"
                _seen=$_now
            fi
            if [ $((_now - _seen)) -lt 1 ]; then
                continue
            fi
            [ -f "$_d/.ksu_hot_install" ] && continue

            _ids="$_ids $_id"
        done
    fi
    [ "$_candidate" = "1" ] && _active=1

    # 管理器里点了卸载（写入 remove 标记）的模块：直接热卸载
    if [ "$_has_remove" = "1" ]; then
        for _d in "$MODULES_DIR"/*; do
            [ -d "$_d" ] || continue
            [ -f "$_d/remove" ] || continue
            _id=${_d##*/}
            valid_id "$_id" || continue
            [ "$_id" = "$MODULE_ID" ] && continue
            is_metamodule_dir "$_d" && continue
            case " $_ids " in
                *" $_id "*) continue ;;
            esac
            _ids="$_ids $_id"
        done
    fi

    if [ -n "$_ids" ]; then
        _active=1
        _changed=1
        # 本批一起交给 hot_apply，交给它统一加锁、统一处理 Zygote
        "$BB" sh "$APPLY" $_ids </dev/null >/dev/null 2>&1

        for _id in $_ids; do
            _r=$(cat "$STATE_DIR/$_id.result" 2>/dev/null)
            case "$_r" in
                ok|skip)
                    rm -f "$STATE_DIR/$_id.result" "$STATE_DIR/$_id" "$STATE_DIR/$_id.fail" 2>/dev/null
                    ;;
                busy)
                    # 锁冲突未执行：保留时间戳，下轮重试，不计失败
                    rm -f "$STATE_DIR/$_id.result" 2>/dev/null
                    ;;
                *)
                    _count=$(cat "$STATE_DIR/$_id.fail" 2>/dev/null)
                    case "$_count" in ''|*[!0-9]*) _count=0 ;; esac
                    _count=$((_count + 1))
                    echo "$_count" > "$STATE_DIR/$_id.fail"
                    echo "$_now" > "$STATE_DIR/$_id"
                    rm -f "$STATE_DIR/$_id.result" 2>/dev/null
                    if [ "$_count" -ge 3 ]; then
                        : > "$SKIP_DIR/$_id"
                        say "模块 $_id 连续 $_count 次应用失败，已加入跳过列表（$SKIP_DIR/$_id）"
                    fi
                    ;;
            esac
            rm -f "$STATE_DIR/$_id.result" 2>/dev/null
        done
    fi

    # 每 30 分钟清理一次 trash 里的旧版本目录（1 小时/8 个/256MB 上限）
    if [ $((_now - _last_clean)) -gt 1800 ]; then
        cleanup_trash
        _last_clean=$_now
        _changed=1
    fi

    # 空闲时约 32 秒刷新一次状态；有待处理任务时每轮刷新
    if [ "$_active" = "1" ] || [ "$_changed" = "1" ] || [ $((_tick - _last_status)) -ge 16 ]; then
        refresh_status
        _last_status=$_tick
    fi

    if [ "$_active" = "1" ]; then
        sleep 1
    else
        sleep 2
    fi
done

say "热安装守护进程已停止"
refresh_status
_daemon_cleanup
