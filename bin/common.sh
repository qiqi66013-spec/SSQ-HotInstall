#!/system/bin/sh
# 公共变量、函数与快照/回滚/保护逻辑。所有路径都可由测试环境通过环境变量覆盖。

ADB_DIR=${KSU_ADB_DIR:-/data/adb}
KSU_WORK_DIR=${KSU_WORK_DIR:-$ADB_DIR/ksu}
BB=${KSU_BB:-$KSU_WORK_DIR/bin/busybox}
KSUD=${KSU_KSUD:-$ADB_DIR/ksud}
MODULES_DIR=$ADB_DIR/modules
UPDATE_DIR=$ADB_DIR/modules_update
METAMODULE_DIR=$ADB_DIR/metamodule

MODULE_ID=hot_install_helper
MODULE_DIR=$MODULES_DIR/$MODULE_ID
MODULE_VERSION=""
if [ -f "$MODULE_DIR/module.prop" ]; then
    while IFS='=' read -r _hi_ver_k _hi_ver_v || [ -n "$_hi_ver_k" ]; do
        if [ "$_hi_ver_k" = version ]; then
            MODULE_VERSION=${_hi_ver_v%$'\r'}
            break
        fi
    done < "$MODULE_DIR/module.prop"
fi
[ -n "$MODULE_VERSION" ] || MODULE_VERSION=2.8.1
HELPER_DIR=${KSU_HELPER_DIR:-$ADB_DIR/hot_install_helper}
STATE_DIR=$HELPER_DIR/state
TRASH_DIR=$HELPER_DIR/trash
SKIP_DIR=$HELPER_DIR/skip
LOCK_DIR=$HELPER_DIR/lock
PROPS_DIR=$HELPER_DIR/props
SNAP_ROOT=$HELPER_DIR/snapshots
VERIFY_DIR=$HELPER_DIR/verify
ERROR_DIR=$HELPER_DIR/errors
EXPORT_DIR=$HELPER_DIR/export
PID_FILE=$HELPER_DIR/daemon.pid
LOG_FILE=$HELPER_DIR/hot_apply.log
STATUS_FILE=$HELPER_DIR/status
BOOT_STATE=$HELPER_DIR/boot.state
LAST_GOOD=$HELPER_DIR/last_good.list
PENDING_BOOT=$HELPER_DIR/pending_boot
RESCUE_STATE=$HELPER_DIR/rescue.state
RESCUE_DISABLED_LIST=$HELPER_DIR/rescue_disabled.list
RELOAD_STATE=$HELPER_DIR/reload.state
RELOAD_LOCK=$HELPER_DIR/reload.lock
SNAPSHOT_BLACKLIST_FILE=$HELPER_DIR/snapshot_blacklist
LOG_MAX=131072
APPLY=$MODULE_DIR/bin/hot_apply.sh

NO_AUTO_FILE=$MODULE_DIR/no_auto
AUTO_ZYGOTE_FILE=$MODULE_DIR/auto_zygote
NO_MOUNT_FILE=$MODULE_DIR/no_mount_system
AUTO_UPDATE_FILE=$MODULE_DIR/auto_update
UPDATE_RESULT=$HELPER_DIR/update.result
LSP_DIR=$HELPER_DIR/lsp
LSP_TARGETS_FILE=$HELPER_DIR/lsp_targets.conf
META_ZIP=$MODULE_DIR/bin/meta-overlayfs.zip

# 可在 $HELPER_DIR/config 中覆盖这些默认值
SNAP_KEEP=3
SNAP_MAX_MB=200
SERVICE_TIMEOUT=120
BOOT_TIMEOUT=180
RESCUE_FAIL_LIMIT=3
TRASH_KEEP_SEC=3600
TRASH_MAX_MB=256
TRASH_KEEP_COUNT=8
CRITICAL_MODULES="tgproxy hot_install_helper"
RESCUE_WHITELIST="tgproxy hot_install_helper"
SNAPSHOT_BLACKLIST=""
[ -f "$HELPER_DIR/config" ] && . "$HELPER_DIR/config"

mkdir -p "$HELPER_DIR" "$STATE_DIR" "$TRASH_DIR" "$SKIP_DIR" "$PROPS_DIR" "$SNAP_ROOT" "$VERIFY_DIR" "$ERROR_DIR" "$EXPORT_DIR" "$LSP_DIR" 2>/dev/null

# 只写日志、不输出到标准输出（供 WebUI/后台内部逻辑用）
logonly() {
    _line="[$(date '+%m-%d %H:%M:%S')] $*"
    echo "$_line" >> "$LOG_FILE" 2>/dev/null
}

# 单行日志：写入日志文件并回显到标准输出（action.sh 会显示在管理器里）
say() {
    _line="[$(date '+%m-%d %H:%M:%S')] $*"
    echo "$_line"
    echo "$_line" >> "$LOG_FILE" 2>/dev/null
}

rotate_log() {
    if [ -f "$LOG_FILE" ]; then
        _size=$(wc -c < "$LOG_FILE" 2>/dev/null)
        case "$_size" in
            ''|*[!0-9]*) _size=0 ;;
        esac
        if [ "$_size" -gt "$LOG_MAX" ]; then
            mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null
        fi
    fi
}

# 保留失败时的错误日志，最多 20 份
record_error() {
    _eid=$1
    shift
    mkdir -p "$ERROR_DIR" 2>/dev/null
    _ef="$ERROR_DIR/${_eid}-$(date +%Y%m%d-%H%M%S).log"
    {
        echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "module=$_eid"
        echo "reason=$*"
        echo "--- log tail ---"
        tail -n 100 "$LOG_FILE" 2>/dev/null
    } > "$_ef" 2>/dev/null
    _ei=0
    for _oldf in $(ls -1t "$ERROR_DIR" 2>/dev/null); do
        _ei=$((_ei + 1))
        [ "$_ei" -gt 20 ] && rm -f "$ERROR_DIR/$_oldf" 2>/dev/null
    done
    return 0
}

# 是否正在执行 `ksud module install`（避免安装还没结束就抢走模块目录）
install_running() {
    # 用 busybox pgrep 代替每秒遍历 /proc 逐个 fork tr，避免守护进程常驻时高 CPU/耗电
    if [ -n "$BB" ] && "$BB" pgrep -f "module install" >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

valid_id() {
    case "$1" in
        ''|*[!A-Za-z0-9._-]*|.*) return 1 ;;
    esac
    return 0
}

# 是否是元模块（元模块只能重启生效）
is_metamodule_dir() {
    [ -f "$1/module.prop" ] || return 1
    grep -Eq '^metamodule[[:space:]]*=[[:space:]]*(1|true|TRUE|yes|on)[[:space:]]*$' "$1/module.prop" 2>/dev/null
}

# 是否是需要注入 Zygote 的模块（Zygisk / LSPosed 一类）
is_zygote_module() {
    _zd=$1
    for _zsub in zygisk zygisk64 lib/zygisk lib64/zygisk system/lib64/zygisk; do
        [ -d "$_zd/$_zsub" ] && return 0
    done
    for _zf in "$_zd"/*zygisk* "$_zd/lib"/*zygisk*; do
        [ -e "$_zf" ] && return 0
    done
    [ -f "$_zd/module.prop" ] || return 1
    grep -Eqi '^name=.*(zygisk|lsposed|zygote)|^description=.*(zygisk|lsposed|zygote)|^zygisk[[:space:]]*=[[:space:]]*(1|true|yes|on)' "$_zd/module.prop" 2>/dev/null
}

daemon_running() {
    [ -f "$PID_FILE" ] || return 1
    _dp=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$_dp" ] || return 1
    kill -0 "$_dp" 2>/dev/null || return 1
    # 防止 PID 被其它进程复用导致误判守护进程还活着（匹配本模块完整路径）
    _dcmd=$(tr '\0' ' ' < "/proc/$_dp/cmdline" 2>/dev/null)
    case "$_dcmd" in
        *"$MODULE_DIR/bin/daemon.sh"*) return 0 ;;
    esac
    return 1
}

# ===== 统一锁管理（hot_apply / reload_worker 共用） =====
_lock_pid_alive() {
    _lpa_pid=$1
    [ -n "$_lpa_pid" ] && kill -0 "$_lpa_pid" 2>/dev/null || return 1
    _lpa_cmd=$(tr '\0' ' ' < "/proc/$_lpa_pid/cmdline" 2>/dev/null)
    case "$_lpa_cmd" in
        *webui.sh*|*hot_apply.sh*|*reload_worker.sh*|*update_worker.sh*) return 0 ;;
    esac
    return 1
}

lock_active() {
    [ -d "$LOCK_DIR" ] || return 1
    _lact_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
    [ "$_lact_pid" = "$$" ] && return 0
    if _lock_pid_alive "$_lact_pid"; then
        return 0
    fi
    rm -rf "$LOCK_DIR" 2>/dev/null
    return 1
}

lock_acquire() {
    _la_try=0
    while [ "$_la_try" -lt 3 ]; do
        if mkdir "$LOCK_DIR" 2>/dev/null; then
            echo $$ > "$LOCK_DIR/pid" 2>/dev/null
            _LOCK_HELD=1
            return 0
        fi
        if lock_active; then
            return 1
        fi
        _la_try=$((_la_try + 1))
    done
    return 1
}

lock_release() {
    if [ "${_LOCK_HELD:-0}" = "1" ]; then
        _lr_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
        if [ "$_lr_pid" = "$$" ] || [ -z "$_lr_pid" ]; then
            rm -rf "$LOCK_DIR" 2>/dev/null
        fi
        _LOCK_HELD=0
    fi
}

_reload_lock_pid_alive() {
    _rla_pid=$1
    [ -n "$_rla_pid" ] && kill -0 "$_rla_pid" 2>/dev/null || return 1
    _rla_cmd=$(tr '\0' ' ' < "/proc/$_rla_pid/cmdline" 2>/dev/null)
    case "$_rla_cmd" in
        *reload_worker.sh*) return 0 ;;
    esac
    return 1
}

reload_lock_active() {
    [ -d "$RELOAD_LOCK" ] || return 1
    _rlact_pid=$(cat "$RELOAD_LOCK/pid" 2>/dev/null)
    [ "$_rlact_pid" = "$$" ] && return 0
    if _reload_lock_pid_alive "$_rlact_pid"; then
        return 0
    fi
    rm -rf "$RELOAD_LOCK" 2>/dev/null
    return 1
}

update_lock_active() {
    [ -d "$HELPER_DIR/update.lock" ] || return 1
    _uact_pid=$(cat "$HELPER_DIR/update.lock/pid" 2>/dev/null)
    if [ -n "$_uact_pid" ] && kill -0 "$_uact_pid" 2>/dev/null; then
        _uact_cmd=$(tr '\0' ' ' < "/proc/$_uact_pid/cmdline" 2>/dev/null)
        case "$_uact_cmd" in
            *update_worker.sh*) return 0 ;;
        esac
    fi
    _uact_age=$(( $(date +%s) - $("$BB" stat -c %Y "$HELPER_DIR/update.lock" 2>/dev/null || echo 0) ))
    if [ "$_uact_age" -lt 15 ]; then
        return 0
    fi
    rm -rf "$HELPER_DIR/update.lock" 2>/dev/null
    return 1
}

module_prop_val() {
    [ -f "$1/module.prop" ] || return 0
    _mpv_key=$2
    while IFS='=' read -r _mpv_k _mpv_v || [ -n "$_mpv_k" ]; do
        if [ "$_mpv_k" = "$_mpv_key" ]; then
            printf '%s' "${_mpv_v%$'\r'}"
            return 0
        fi
    done < "$1/module.prop"
}

# 统计待生效模块数并写入状态文件（WebUI / action.sh 读取），只做轻量操作
refresh_status() {
    _pending=0
    for _sd in "$UPDATE_DIR"/*; do
        [ -d "$_sd" ] || continue
        [ "${_sd##*/}" = "$MODULE_ID" ] && continue
        is_metamodule_dir "$_sd" && continue
        _pending=$((_pending + 1))
    done
    _dr=0
    daemon_running && _dr=1
    _auto=1
    [ -f "$NO_AUTO_FILE" ] && _auto=0
    _zyg=0
    [ -f "$AUTO_ZYGOTE_FILE" ] && _zyg=1
    _au=0
    [ -f "$AUTO_UPDATE_FILE" ] && _au=1
    _bs=""
    if [ -f "$BOOT_STATE" ]; then
        while IFS='=' read -r _rsk _rsv; do
            if [ "$_rsk" = state ]; then _bs=$_rsv; break; fi
        done < "$BOOT_STATE"
    fi
    [ -n "$_bs" ] || _bs=ok
    _vc=0
    for _vf in "$VERIFY_DIR"/*; do
        [ -f "$_vf" ] && _vc=$((_vc + 1))
    done
    _lc=""
    if [ -f "$PENDING_BOOT" ]; then
        _lcline=""
        while IFS= read -r _pbline; do _lcline=$_pbline; done < "$PENDING_BOOT"
        _lc=${_lcline%%|*}
    fi
    _rfail=0
    _rres=ok
    if [ -f "$RESCUE_STATE" ]; then
        while IFS='=' read -r _rck _rcv; do
            case "$_rck" in
                fail_streak) _rfail=$_rcv ;;
                last_result) _rres=$_rcv ;;
            esac
        done < "$RESCUE_STATE"
        case "$_rfail" in ''|*[!0-9]*) _rfail=0 ;; esac
        [ -n "$_rres" ] || _rres=ok
    fi
    _meta=0
    metamodule_mounted && _meta=1
    _lsp=0
    if [ -d "$ADB_DIR/lspd" ] || [ -d "$MODULES_DIR/zygisk_lsposed" ]; then
        _lsp=1
    fi
    _new="version=$MODULE_VERSION
daemon=$_dr
pending=$_pending
auto=$_auto
zygote=$_zyg
autoupdate=$_au
boot=$_bs
verify=$_vc
last_changed=$_lc
rescue_fail=$_rfail
rescue_result=$_rres
meta=$_meta
lsp=$_lsp"
    _old=$(cat "$STATUS_FILE" 2>/dev/null)
    if [ "$_old" != "$_new" ]; then
        printf '%s\n' "$_new" > "$STATUS_FILE" 2>/dev/null
    fi
}

# 发一条系统通知（失败静默，不影响热安装）
notify() {
    [ "${HOTINSTALL_NOTIFY:-1}" = "1" ] || return 0
    [ -x /system/bin/cmd ] || return 0
    /system/bin/cmd notification post -S bigtext -t "SSQ热安装" hot_install_helper "$*" >/dev/null 2>&1
    return 0
}

# 清理 7 天前挪走的旧模块目录
cleanup_trash() {
    _nowc=$(date +%s)
    _tkeep=$TRASH_KEEP_COUNT
    _tmaxmb=$TRASH_MAX_MB
    _tsec=$TRASH_KEEP_SEC
    case "$_tkeep" in ''|*[!0-9]*|0) _tkeep=8 ;; esac
    case "$_tmaxmb" in ''|*[!0-9]*|0) _tmaxmb=256 ;; esac
    case "$_tsec" in ''|*[!0-9]*|0) _tsec=3600 ;; esac
    _tmax=$((_tmaxmb * 1024))
    # 先删超过保留时间的旧版本目录
    for _td in "$TRASH_DIR"/*; do
        [ -d "$_td" ] || continue
        _tm=$("$BB" stat -c %Y "$_td" 2>/dev/null)
        case "$_tm" in ''|*[!0-9]*) continue ;; esac
        if [ $((_nowc - _tm)) -gt "$_tsec" ]; then
            rm -rf "$_td" 2>/dev/null
        fi
    done
    # 再限制数量与总占用，避免高频更新把旧模块副本堆到几个 GB
    _tcnt=0
    _tsum=0
    for _tn in $(ls -1t "$TRASH_DIR" 2>/dev/null); do
        _td="$TRASH_DIR/$_tn"
        [ -d "$_td" ] || continue
        _tcnt=$((_tcnt + 1))
        if [ "$_tcnt" -gt "$_tkeep" ]; then
            rm -rf "$_td" 2>/dev/null
            continue
        fi
        _tsz=$(dir_kb "$_td")
        case "$_tsz" in ''|*[!0-9]*) _tsz=0 ;; esac
        _tsum=$((_tsum + _tsz))
        if [ "$_tsum" -gt "$_tmax" ]; then
            rm -rf "$_td" 2>/dev/null
        fi
    done
    # 清理已不存在模块的快照/属性记录/跳过/验证记录，避免卸载后残留
    for _smd in "$SNAP_ROOT"/*; do
        [ -d "$_smd" ] || continue
        _sid=${_smd##*/}
        [ "$_sid" = "$MODULE_ID" ] && continue
        [ -d "$MODULES_DIR/$_sid" ] || rm -rf "$_smd" 2>/dev/null
    done
    for _spd in "$PROPS_DIR"/*; do
        [ -d "$_spd" ] || continue
        _sid=${_spd##*/}
        [ -d "$MODULES_DIR/$_sid" ] || rm -rf "$_spd" 2>/dev/null
    done
    for _sf in "$SKIP_DIR"/* "$VERIFY_DIR"/*; do
        [ -e "$_sf" ] || continue
        _sid=${_sf##*/}
        [ -d "$MODULES_DIR/$_sid" ] || rm -rf "$_sf" 2>/dev/null
    done
    # 清理下载/解包/导入等临时文件和超过 1 天的状态文件
    for _td in "$HELPER_DIR/update"/* "$HELPER_DIR/tmp"/*; do
        [ -e "$_td" ] || continue
        _tm=$("$BB" stat -c %Y "$_td" 2>/dev/null)
        case "$_tm" in ''|*[!0-9]*) continue ;; esac
        [ $((_nowc - _tm)) -gt 3600 ] && rm -rf "$_td" 2>/dev/null
    done
    for _sf in "$STATE_DIR"/*; do
        [ -e "$_sf" ] || continue
        _tm=$("$BB" stat -c %Y "$_sf" 2>/dev/null)
        case "$_tm" in ''|*[!0-9]*) continue ;; esac
        [ $((_nowc - _tm)) -gt 86400 ] && rm -rf "$_sf" 2>/dev/null
    done
    # 清理已卸载模块在元模块内容目录中的残留
    if [ -d "$METAMODULE_DIR/mnt" ]; then
        for _mmd in "$METAMODULE_DIR/mnt"/*; do
            [ -d "$_mmd" ] || continue
            _mmid=${_mmd##*/}
            [ -d "$MODULES_DIR/$_mmid" ] || rm -rf "$_mmd" 2>/dev/null
        done
    fi
    # 错误日志最多保留 7 天
    for _ef in "$ERROR_DIR"/*; do
        [ -f "$_ef" ] || continue
        _tm=$("$BB" stat -c %Y "$_ef" 2>/dev/null)
        case "$_tm" in ''|*[!0-9]*) continue ;; esac
        [ $((_nowc - _tm)) -gt 604800 ] && rm -f "$_ef" 2>/dev/null
    done
}

# 启动自检：把关键环境信息写进日志，便于排查
selfcheck() {
    say "=== 自检 ==="
    if [ -x "$BB" ]; then
        say "busybox: $BB"
    else
        say "! 找不到 busybox: $BB"
    fi
    if [ -x "$KSUD" ]; then
        say "ksud: $KSUD"
    else
        say "! 找不到 ksud: $KSUD"
    fi
    if [ -x /system/bin/nsenter ]; then
        if /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
            say "init 挂载命名空间: 可用"
        else
            say "! 无法进入 init 挂载命名空间，分区挂载可能不生效"
        fi
    else
        say "! 没有 /system/bin/nsenter，热应用无法切换 init 挂载命名空间"
    fi
    if [ -f "$METAMODULE_DIR/metamount.sh" ]; then
        say "元模块: 已检测到 ${METAMODULE_DIR}/metamount.sh"
    else
        say "元模块: 未检测到（system/ 分区文件需重启生效）"
    fi
    say "快照保留: 每模块 $SNAP_KEEP 版，总上限 ${SNAP_MAX_MB}MB；服务检查 ${SERVICE_TIMEOUT}s；开机兜底 ${BOOT_TIMEOUT}s"
    [ -f "$NO_AUTO_FILE" ] && say "自动模式: 已关闭（$NO_AUTO_FILE）"
    [ -f "$AUTO_ZYGOTE_FILE" ] && say "自动重启 Zygote: 已开启"
    [ -f "$NO_MOUNT_FILE" ] && say "自动重挂载分区: 已关闭（$NO_MOUNT_FILE）"
    return 0
}

# ===== 运行模块阶段脚本 =====
run_module_stage() {
    _msdir=$1
    _msstage=$2
    _msmode=$3
    _msrc=${4:-}
    _mspid=${5:-}
    _msf="$_msdir/$_msstage.sh"
    [ -f "$_msf" ] || return 0
    say "  执行 $_msstage.sh"
    (
        cd "$_msdir" || exit 1
        export MODDIR="$_msdir"
        export KSU=true
        export KSU_MODULE="${_msdir##*/}"
        export ASH_STANDALONE=1
        export PATH="$PATH:$KSU_WORK_DIR/bin"
        if [ "$_msmode" = wait ]; then
            "$BB" timeout 10 "$BB" sh "$_msf" </dev/null >>"$LOG_FILE" 2>&1
        elif [ -n "$_msrc" ]; then
            # 记录 service.sh 退出码与包装进程 PID，供 verify_tick 精准校验
            rm -f "$_msrc" "$_mspid" 2>/dev/null
            "$BB" setsid "$BB" sh -c 'sh "$1" </dev/null >>"$2" 2>&1; _rc=$?; _tmp="$3.tmp.$$"; printf "%s\n" "$_rc" > "$_tmp" && mv -f "$_tmp" "$3"' sh "$_msf" "$LOG_FILE" "$_msrc" >/dev/null 2>&1 &
            [ -n "$_mspid" ] && echo $! > "$_mspid" 2>/dev/null
        else
            "$BB" setsid "$BB" sh "$_msf" </dev/null >>"$LOG_FILE" 2>&1 &
        fi
    )
}

# ===== system.prop 记录与还原 =====
# 另一个启用模块是否也定义了该 system.prop 键；返回 0 并输出其值
prop_other_value() {
    _pov_key=$1
    _pov_self=$2
    for _pov_d in "$MODULES_DIR"/*; do
        [ -d "$_pov_d" ] || continue
        _pov_id=${_pov_d##*/}
        [ "$_pov_id" = "$_pov_self" ] && continue
        [ "$_pov_id" = "$MODULE_ID" ] && continue
        [ -f "$_pov_d/module.prop" ] || continue
        [ -f "$_pov_d/disable" ] && continue
        [ -f "$_pov_d/remove" ] && continue
        [ -f "$_pov_d/system.prop" ] || continue
        while IFS='=' read -r _pov_k _pov_v || [ -n "$_pov_k" ]; do
            _pov_k=${_pov_k%$'\r'}
            if [ "$_pov_k" = "$_pov_key" ]; then
                printf '%s' "${_pov_v%$'\r'}"
                return 0
            fi
        done < "$_pov_d/system.prop"
    done
    return 1
}

module_has_partition_dirs() {
    _mhp_dir=$1
    [ -d "$_mhp_dir" ] || return 1
    for _mhp_p in system vendor product system_ext odm oem; do
        [ -d "$_mhp_dir/$_mhp_p" ] && return 0
    done
    return 1
}

# 重新执行元模块挂载（meta-overlayfs 等），失败返回 1
metamount_remount() {
    [ -f "$NO_MOUNT_FILE" ] && return 0
    [ -f "$METAMODULE_DIR/metamount.sh" ] || return 1
    (
        export ASH_STANDALONE=1 KSU=true PATH="$PATH:$KSU_WORK_DIR/bin"
        "$BB" sh "$METAMODULE_DIR/metamount.sh" </dev/null >>"$LOG_FILE" 2>&1
    )
}

# ===== 热重载元模块 / LSPosed 热安装支持 =====
metamodule_mounted() {
    [ -f "$METAMODULE_DIR/metamount.sh" ] || return 1
    grep -q " $METAMODULE_DIR/mnt " /proc/mounts 2>/dev/null && return 0
    return 1
}

metamodule_status() {
    _ms_enabled=0
    _ms_installed=0
    _ms_pending=0
    _ms_name=""
    _ms_version=""
    if [ -f "$METAMODULE_DIR/metamount.sh" ]; then
        _ms_installed=1
        _ms_name=$(module_prop_val "$METAMODULE_DIR" name)
        _ms_version=$(module_prop_val "$METAMODULE_DIR" version)
        if metamodule_mounted; then
            _ms_enabled=1
        else
            _ms_pending=1
        fi
    fi
    if [ "$_ms_installed" = "0" ]; then
        for _ms_d in "$MODULES_DIR"/*; do
            [ -d "$_ms_d" ] || continue
            if is_metamodule_dir "$_ms_d"; then
                _ms_installed=1
                _ms_name=$(module_prop_val "$_ms_d" name)
                _ms_version=$(module_prop_val "$_ms_d" version)
                break
            fi
        done
    fi
    if [ "$_ms_installed" = "0" ]; then
        for _ms_d in "$UPDATE_DIR"/*; do
            [ -d "$_ms_d" ] || continue
            if is_metamodule_dir "$_ms_d"; then
                _ms_installed=1
                _ms_pending=1
                _ms_name=$(module_prop_val "$_ms_d" name)
                _ms_version=$(module_prop_val "$_ms_d" version)
                break
            fi
        done
    fi
    if [ "$_ms_installed" = "1" ] && [ "$_ms_enabled" = "0" ]; then
        _ms_pending=1
    fi
    [ -n "$_ms_name" ] || _ms_name="meta-overlayfs"
    echo "enabled=$_ms_enabled"
    echo "installed=$_ms_installed"
    echo "pending=$_ms_pending"
    echo "name=$_ms_name"
    echo "version=$_ms_version"
}

copy_selinux_contexts() {
    _csc_src=$1
    _csc_dst=$2
    command -v chcon >/dev/null 2>&1 || return 0
    [ -n "$_csc_src" ] && [ -n "$_csc_dst" ] || return 0
    [ -e "$_csc_src" ] && [ -e "$_csc_dst" ] || return 0
    if [ -L "$_csc_src" ]; then
        chcon -h --reference="$_csc_src" "$_csc_dst" 2>/dev/null || true
    else
        chcon --reference="$_csc_src" "$_csc_dst" 2>/dev/null || true
    fi
    "$BB" find "$_csc_src" -print 2>/dev/null | while IFS= read -r _csc_p; do
        [ "$_csc_p" = "$_csc_src" ] && continue
        _csc_rel=${_csc_p#"$_csc_src"/}
        _csc_t="$_csc_dst/$_csc_rel"
        if [ -e "$_csc_t" ] || [ -L "$_csc_t" ]; then
            if [ -L "$_csc_p" ]; then
                chcon -h --reference="$_csc_p" "$_csc_t" 2>/dev/null || true
            else
                chcon --reference="$_csc_p" "$_csc_t" 2>/dev/null || true
            fi
        fi
    done
}

# 把模块的 system/vendor 等分区文件同步到 meta-overlayfs 的 mnt/<id>/ 目录
# 返回 0：有内容新增或旧内容被清理；返回 1：无需处理或失败
sync_meta_content() {
    _smc_id=$1
    _smc_dir=$2
    [ -d "$METAMODULE_DIR/mnt" ] || return 1
    _smc_dst="$METAMODULE_DIR/mnt/$_smc_id"
    _smc_had=0
    [ -d "$_smc_dst" ] && _smc_had=1
    rm -rf "$_smc_dst" 2>/dev/null
    _smc_any=0
    for _smc_p in system vendor product system_ext odm oem; do
        [ -d "$_smc_dir/$_smc_p" ] || continue
        mkdir -p "$_smc_dst" 2>/dev/null || continue
        if "$BB" cp -af "$_smc_dir/$_smc_p" "$_smc_dst/" 2>/dev/null; then
            copy_selinux_contexts "$_smc_dir/$_smc_p" "$_smc_dst/$_smc_p"
            _smc_any=1
        fi
    done
    if [ "$_smc_any" = "1" ] || [ "$_smc_had" = "1" ]; then
        return 0
    fi
    return 1
}

# 追加 LSPosed 热重载目标应用配置（每行：包名 或 包名|Activity）
lsp_append_target_lines() {
    _lat_file=$1
    [ -f "$_lat_file" ] || return 0
    while IFS= read -r _lat_line; do
        _lat_line=${_lat_line%%#*}
        _lat_line=${_lat_line%$'\r'}
        _lat_line=${_lat_line#"${_lat_line%%[![:space:]]*}"}
        _lat_line=${_lat_line%"${_lat_line##*[![:space:]]}"}
        [ -n "$_lat_line" ] || continue
        case "$_lat_line" in *"|"*) ;; *) _lat_line="$_lat_line|" ;; esac
        if [ -z "${LSP_TARGETS:-}" ]; then
            LSP_TARGETS="$_lat_line"
        else
            case "
$LSP_TARGETS
" in
                *"
$_lat_line
"*) ;;
                *) LSP_TARGETS="$LSP_TARGETS
$_lat_line" ;;
            esac
        fi
    done < "$_lat_file"
}

# 扫描模块内带 assets/xposed_init 的 APK，自动 pm install，并读取目标应用列表
lsp_install_module_apks() {
    _lia_dir=$1
    _lia_id=$2
    _lia_found=0
    _lia_tmp="$HELPER_DIR/tmp/lsp_apks.$$"
    mkdir -p "$HELPER_DIR/tmp" 2>/dev/null
    "$BB" find "$_lia_dir" -maxdepth 4 -type f -name '*.apk' 2>/dev/null | grep -v '/webroot/' > "$_lia_tmp" 2>/dev/null
    while IFS= read -r _lia_apk; do
        [ -f "$_lia_apk" ] || continue
        "$BB" unzip -l "$_lia_apk" 2>/dev/null | grep -q 'assets/xposed_init' || continue
        _lia_found=1
        say "  检测到 LSPosed 模块 APK：${_lia_apk##*/}，正在安装"
        _lia_out=""
        _lia_rc=1
        _lia_try=0
        while [ "$_lia_try" -lt 3 ]; do
            _lia_try=$((_lia_try + 1))
            if command -v pm >/dev/null 2>&1; then
                _lia_out=$(pm install -r --user 0 "$_lia_apk" 2>&1)
                _lia_rc=$?
            elif command -v cmd >/dev/null 2>&1; then
                _lia_out=$(cmd package install -r --user 0 "$_lia_apk" 2>&1)
                _lia_rc=$?
            fi
            case "$_lia_out" in *Success*|*success*) _lia_rc=0 ;; esac
            [ "$_lia_rc" = "0" ] && break
            "$BB" sleep 2
        done
        if [ "$_lia_rc" = "0" ]; then
            say "  ✓ LSPosed 模块 APK 已安装：${_lia_apk##*/}"
            printf '%s|%s|%s\n' "$_lia_id" "${_lia_apk##*/}" "$(date +%s)" >> "$LSP_DIR/installed.log" 2>/dev/null
        else
            say "  ! LSPosed 模块 APK 安装失败：${_lia_apk##*/}（${_lia_out%%$'\n'*}）"
            record_error "$_lia_id" "LSPosed APK 安装失败：${_lia_apk##*/}"
            notify "LSPosed 模块 APK 安装失败：${_lia_apk##*/}"
        fi
    done < "$_lia_tmp"
    rm -f "$_lia_tmp" 2>/dev/null
    if [ "$_lia_found" = "1" ]; then
        LSP_INSTALLED=1
        lsp_append_target_lines "$_lia_dir/lsp_targets.conf"
        lsp_append_target_lines "$_lia_dir/targets.conf"
        _lia_mp=$(module_prop_val "$_lia_dir" lsp_targets)
        if [ -n "$_lia_mp" ]; then
            _lia_mt="$HELPER_DIR/tmp/lsp_prop.$$"
            printf '%s' "$_lia_mp" | tr ',; ' '\n\n\n' > "$_lia_mt" 2>/dev/null
            lsp_append_target_lines "$_lia_mt"
            rm -f "$_lia_mt" 2>/dev/null
        fi
        lsp_append_target_lines "$LSP_TARGETS_FILE"
    fi
    return 0
}

# 强停并延时重开 LSPosed 目标应用
lsp_restart_targets() {
    [ -n "${LSP_TARGETS:-}" ] || return 0
    _lrt_tmp="$HELPER_DIR/tmp/lsp_targets.$$"
    mkdir -p "$HELPER_DIR/tmp" 2>/dev/null
    : > "$_lrt_tmp" 2>/dev/null
    _lrt_oldifs=$IFS
    IFS='
'
    for _lrt_line in $LSP_TARGETS; do
        _lrt_pkg=${_lrt_line%%|*}
        case "$_lrt_pkg" in ''|*[!A-Za-z0-9._]*) continue ;; esac
        if [ "$_lrt_pkg" = "com.android.systemui" ] || [ "$_lrt_pkg" = "system" ]; then
            say "  LSPosed：$_lrt_pkg 属于系统界面/系统框架，跳过强停"
            continue
        fi
        printf '%s\n' "$_lrt_line" >> "$_lrt_tmp"
    done
    IFS=$_lrt_oldifs
    [ -s "$_lrt_tmp" ] || { rm -f "$_lrt_tmp"; return 0; }
    IFS='
'
    for _lrt_line in $(cat "$_lrt_tmp" 2>/dev/null); do
        _lrt_pkg=${_lrt_line%%|*}
        am force-stop "$_lrt_pkg" >/dev/null 2>&1
        say "  LSPosed：已强制停止 $_lrt_pkg"
    done
    IFS=$_lrt_oldifs
    "$BB" sleep 2
    IFS='
'
    for _lrt_line in $(cat "$_lrt_tmp" 2>/dev/null); do
        _lrt_pkg=${_lrt_line%%|*}
        _lrt_comp=""
        case "$_lrt_line" in *"|"?*) _lrt_comp=${_lrt_line#*|} ;; esac
        if [ -z "$_lrt_comp" ]; then
            _lrt_comp=$(cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$_lrt_pkg" 2>/dev/null | tail -n 1)
        fi
        case "$_lrt_comp" in
            */*)
                if am start -n "$_lrt_comp" >/dev/null 2>&1; then
                    say "  LSPosed：已重新打开 $_lrt_pkg"
                else
                    say "  ! LSPosed：打开失败 $_lrt_pkg（$_lrt_comp）"
                fi
                ;;
            *)
                say "  LSPosed：$_lrt_pkg 无桌面入口，需手动打开"
                ;;
        esac
    done
    IFS=$_lrt_oldifs
    rm -f "$_lrt_tmp" 2>/dev/null
    return 0
}

restore_removed_props() {
    _rdir=$1
    _rid=$2
    _sp="$PROPS_DIR/$_rid"
    [ -d "$_sp" ] || return 0
    _rpropfile="$_rdir/system.prop"
    for _rf in "$_sp"/*; do
        [ -f "$_rf" ] || continue
        _rname=${_rf##*/}
        case "$_rname" in
            *.unset) _rkey=${_rname%.unset} ;;
            *) _rkey=$_rname ;;
        esac
        [ -n "$_rkey" ] || continue
        if [ -f "$_rpropfile" ] && awk -F= -v k="$_rkey" '$1==k {found=1} END{exit !found}' "$_rpropfile" 2>/dev/null; then
            continue
        fi
        if _rother=$(prop_other_value "$_rkey" "$_rid"); then
            say "  $_rkey 仍由其他模块定义，切换为其他模块的值"
            "$KSUD" resetprop -n "$_rkey" "$_rother" >>"$LOG_FILE" 2>&1
            rm -f "$_sp/$_rkey" "$_sp/$_rkey.unset" 2>/dev/null
            continue
        fi
        say "  还原 system.prop: $_rkey"
        if [ -f "$_sp/$_rkey.unset" ]; then
            "$KSUD" resetprop --delete "$_rkey" >>"$LOG_FILE" 2>&1 || \
                "$KSUD" resetprop -n "$_rkey" "" >>"$LOG_FILE" 2>&1
        else
            _rold=$(cat "$_sp/$_rkey" 2>/dev/null)
            "$KSUD" resetprop -n "$_rkey" "$_rold" >>"$LOG_FILE" 2>&1
        fi
        rm -f "$_sp/$_rkey" "$_sp/$_rkey.unset" 2>/dev/null
    done
}

# 恢复该模块记录过的全部原始属性（回滚时用）
restore_all_props() {
    _raid=$1
    _rasp="$PROPS_DIR/$_raid"
    [ -d "$_rasp" ] || return 0
    for _raf in "$_rasp"/*; do
        [ -f "$_raf" ] || continue
        _raname=${_raf##*/}
        case "$_raname" in
            *.unset) _rakey=${_raname%.unset} ;;
            *) _rakey=$_raname ;;
        esac
        [ -n "$_rakey" ] || continue
        if _raother=$(prop_other_value "$_rakey" "$_raid"); then
            logonly "属性 $_rakey 仍由其他模块定义，切换为其他模块的值"
            "$KSUD" resetprop -n "$_rakey" "$_raother" >>"$LOG_FILE" 2>&1
            rm -f "$_rasp/$_rakey" "$_rasp/$_rakey.unset" 2>/dev/null
            continue
        fi
        logonly "回滚属性: $_rakey"
        if [ -f "$_rasp/$_rakey.unset" ]; then
            "$KSUD" resetprop --delete "$_rakey" >>"$LOG_FILE" 2>&1 || \
                "$KSUD" resetprop -n "$_rakey" "" >>"$LOG_FILE" 2>&1
        else
            _raold=$(cat "$_rasp/$_rakey" 2>/dev/null)
            "$KSUD" resetprop -n "$_rakey" "$_raold" >>"$LOG_FILE" 2>&1
        fi
        rm -f "$_rasp/$_rakey" "$_rasp/$_rakey.unset" 2>/dev/null
    done
    rmdir "$_rasp" 2>/dev/null
}

load_props() {
    _ldir=$1
    _lid=$2
    _lf="$_ldir/system.prop"
    [ -f "$_lf" ] || return 0
    say "  加载 system.prop"
    _lsp="$PROPS_DIR/$_lid"
    mkdir -p "$_lsp" 2>/dev/null
    sed 's/\r$//' "$_lf" 2>/dev/null | while IFS= read -r _line; do
        case "$_line" in
            ''|'#'*) continue ;;
        esac
        case "$_line" in
            *=*) ;;
            *) continue ;;
        esac
        _key=${_line%%=*}
        _val=${_line#*=}
        [ -n "$_key" ] || continue
        if [ ! -f "$_lsp/$_key" ] && [ ! -f "$_lsp/$_key.unset" ]; then
            _old=$(getprop "$_key" 2>/dev/null)
            if [ -z "$_old" ]; then
                : > "$_lsp/$_key.unset" 2>/dev/null
            else
                printf '%s' "$_old" > "$_lsp/$_key" 2>/dev/null
            fi
        fi
        "$KSUD" resetprop -n "$_key" "$_val" >>"$LOG_FILE" 2>&1 || \
            say "  ! resetprop 失败: $_key"
    done
}

# ===== 关键模块 / 快照黑名单 =====
is_critical() {
    _ciid=$1
    [ "$_ciid" = "$MODULE_ID" ] && return 0
    case " $CRITICAL_MODULES " in
        *" $_ciid "*) return 0 ;;
    esac
    return 1
}

is_snapshot_blacklisted() {
    _bkid=$1
    case " $SNAPSHOT_BLACKLIST " in
        *" $_bkid "*) return 0 ;;
    esac
    [ -f "$SNAPSHOT_BLACKLIST_FILE" ] && grep -Fxq "$_bkid" "$SNAPSHOT_BLACKLIST_FILE" 2>/dev/null
}

# ===== 快照 =====
dir_kb() {
    "$BB" du -sk "$1" 2>/dev/null | cut -f1
}

snapshot_checksum() {
    ( cd "$1" 2>/dev/null && "$BB" find . -type f -print0 2>/dev/null | "$BB" sort -z 2>/dev/null | "$BB" xargs -0 -r "$BB" sha256sum 2>/dev/null | "$BB" sha256sum | cut -d' ' -f1 )
}

snapshot_meta_field() {
    [ -f "$1/meta" ] || return 0
    _smf_key=$2
    while IFS='=' read -r _smf_k _smf_v || [ -n "$_smf_k" ]; do
        if [ "$_smf_k" = "$_smf_key" ]; then
            printf '%s' "${_smf_v%$'\r'}"
            return 0
        fi
    done < "$1/meta"
}

# 模块写过的 system.prop 键（按行排序去重）
module_prop_keys() {
    _mpkf="$1/system.prop"
    [ -f "$_mpkf" ] || return 0
    sed 's/\r$//' "$_mpkf" 2>/dev/null | while IFS= read -r _mpkl; do
        case "$_mpkl" in
            ''|'#'*) continue ;;
        esac
        case "$_mpkl" in
            *=*) ;;
            *) continue ;;
        esac
        _mpkk=${_mpkl%%=*}
        [ -n "$_mpkk" ] && printf '%s\n' "$_mpkk"
    done | "$BB" sort -u 2>/dev/null
}

# 模块会改动的 system/vendor 等分区文件路径（相对模块目录）
module_partition_files() {
    _mpfd=$1
    for _mpfp in system vendor product system_ext odm oem; do
        [ -d "$_mpfd/$_mpfp" ] || continue
        ( cd "$_mpfd" 2>/dev/null && "$BB" find "$_mpfp" -type f 2>/dev/null )
    done | "$BB" sort -u 2>/dev/null
}

snapshot_prop_keys() {
    _spk_sd=$1
    if [ -f "$_spk_sd/props.list" ]; then
        cat "$_spk_sd/props.list" 2>/dev/null
    else
        module_prop_keys "$_spk_sd/module"
    fi
}

snapshot_system_files() {
    _ssf_sd=$1
    if [ -f "$_ssf_sd/system_files.list" ]; then
        cat "$_ssf_sd/system_files.list" 2>/dev/null
    else
        module_partition_files "$_ssf_sd/module"
    fi
}

snapshot_total_kb() {
    "$BB" du -sk "$SNAP_ROOT"/*/*/module 2>/dev/null | awk '{s += $1} END {print s + 0}'
}

snapshot_prune() {
    _skeep=$SNAP_KEEP
    case "$_skeep" in ''|*[!0-9]*|0) _skeep=3 ;; esac
    for _pmd in "$SNAP_ROOT"/*; do
        [ -d "$_pmd" ] || continue
        _pcount=0
        for _psd in $(ls -1r "$_pmd" 2>/dev/null); do
            [ -d "$_pmd/$_psd" ] || continue
            if [ -n "${SNAPSHOT_PROTECT:-}" ] && [ "$_pmd/$_psd" = "$SNAPSHOT_PROTECT" ]; then
                continue
            fi
            _pcount=$((_pcount + 1))
            [ "$_pcount" -le "$_skeep" ] && continue
            [ -f "$_pmd/$_psd/locked" ] && continue
            rm -rf "$_pmd/$_psd" 2>/dev/null
        done
        rmdir "$_pmd" 2>/dev/null || true
    done
    _maxkb=$((SNAP_MAX_MB * 1024))
    while :; do
        _total=$(snapshot_total_kb)
        [ "$_total" -le "$_maxkb" ] && break
        _oldest=""
        _oldtime=""
        for _omd in "$SNAP_ROOT"/*/*; do
            [ -d "$_omd/module" ] || continue
            [ -f "$_omd/locked" ] && continue
            if [ -n "${SNAPSHOT_PROTECT:-}" ] && [ "$_omd" = "$SNAPSHOT_PROTECT" ]; then
                continue
            fi
            _ot=$(snapshot_meta_field "$_omd" created)
            case "$_ot" in ''|*[!0-9]*) _ot=0 ;; esac
            if [ -z "$_oldest" ] || [ "$_ot" -lt "$_oldtime" ]; then
                _oldest=$_omd
                _oldtime=$_ot
            fi
        done
        [ -n "$_oldest" ] || break
        rm -rf "$_oldest" 2>/dev/null
    done
}

# 创建快照：snapshot_create <模块ID> <源目录> [标签] [auto:1/0] [来源]
# 成功时仅把快照 ID 输出到标准输出；auto=1 时遵守快照黑名单。
snapshot_create() {
    _cid=$1
    _csrc=$2
    _ctag=${3:-}
    _cauto=${4:-0}
    _csource=${5:-auto}
    valid_id "$_cid" || return 1
    [ -d "$_csrc" ] || return 1
    if [ "$_cauto" = "1" ] && is_snapshot_blacklisted "$_cid"; then
        return 0
    fi
    mkdir -p "$SNAP_ROOT/$_cid" 2>/dev/null || return 1
    _cbase=$(date +%Y%m%d-%H%M%S)
    _csid=$_cbase
    _cn=1
    while [ -e "$SNAP_ROOT/$_cid/$_csid" ]; do
        _csid="${_cbase}-${_cn}"
        _cn=$((_cn + 1))
    done
    _csd="$SNAP_ROOT/$_cid/$_csid"
    mkdir -p "$_csd/module" 2>/dev/null || return 1
    if ! "$BB" cp -a "$_csrc/." "$_csd/module/" 2>/dev/null; then
        rm -rf "$_csd" 2>/dev/null
        return 1
    fi
    _cver=$(module_prop_val "$_csrc" version)
    _cvc=$(module_prop_val "$_csrc" versionCode)
    _cname=$(module_prop_val "$_csrc" name)
    _ctime=$(date +%s)
    _csize=$(dir_kb "$_csd/module")
    _csum=$(snapshot_checksum "$_csd/module")
    # 记录快照对应的 system.prop 键与 system/ 等分区文件路径，回滚前做冲突检查
    module_prop_keys "$_csd/module" > "$_csd/props.list" 2>/dev/null
    module_partition_files "$_csd/module" > "$_csd/system_files.list" 2>/dev/null
    {
        echo "id=$_cid"
        echo "snapshot=$_csid"
        echo "version=$_cver"
        echo "versionCode=$_cvc"
        echo "name=$_cname"
        echo "created=$_ctime"
        echo "size_kb=$_csize"
        echo "checksum=$_csum"
        echo "source=$_csource"
    } > "$_csd/meta" 2>/dev/null
    printf '%s' "$_ctag" > "$_csd/tag" 2>/dev/null
    snapshot_prune >/dev/null 2>&1
    printf '%s\n' "$_csid"
    return 0
}

# 检查把模块 $_1 回滚到快照 $_2 时，是否与其他已安装模块存在属性键或分区文件冲突/重复。
# 输出：prop|<键>|<其它模块ID> / sysfile|<路径>|<其它模块ID> / conflict=<数量>
conflict_check() {
    _ccid=$1
    _ccsnap=$2
    valid_id "$_ccid" || { echo "error=bad_id"; return 1; }
    case "$_ccsnap" in ''|*[!A-Za-z0-9._-]*|.*) echo "error=bad_snapshot"; return 1 ;; esac
    _ccsd="$SNAP_ROOT/$_ccid/$_ccsnap"
    [ -d "$_ccsd/module" ] || { echo "error=missing"; return 1; }
    _cctmp="$HELPER_DIR/tmp/conflict.$$"
    rm -rf "$_cctmp" 2>/dev/null
    mkdir -p "$_cctmp" 2>/dev/null || { echo "error=tmp"; return 1; }
    snapshot_prop_keys "$_ccsd" > "$_cctmp/ownprops"
    snapshot_system_files "$_ccsd" > "$_cctmp/ownfiles"
    _ccn=0
    for _ccd in "$MODULES_DIR"/*; do
        [ -d "$_ccd" ] || continue
        _ccoid=${_ccd##*/}
        [ "$_ccoid" = "$_ccid" ] && continue
        [ "$_ccoid" = "$MODULE_ID" ] && continue
        [ -f "$_ccd/module.prop" ] || continue
        [ -f "$_ccd/disable" ] && continue
        module_prop_keys "$_ccd" > "$_cctmp/otherprops"
        module_partition_files "$_ccd" > "$_cctmp/otherfiles"
        awk -F'\t' 'NR==FNR{a[$0]=1;next} ($0 in a){print "prop|"$0"|'"$_ccoid"'"}' \
            "$_cctmp/ownprops" "$_cctmp/otherprops"
        awk -F'\t' 'NR==FNR{a[$0]=1;next} ($0 in a){print "sysfile|"$0"|'"$_ccoid"'"}' \
            "$_cctmp/ownfiles" "$_cctmp/otherfiles"
    done > "$_cctmp/conflicts"
    _ccn=$(wc -l < "$_cctmp/conflicts" 2>/dev/null | tr -d ' ')
    case "$_ccn" in ''|*[!0-9]*) _ccn=0 ;; esac
    cat "$_cctmp/conflicts" 2>/dev/null | "$BB" sort -u 2>/dev/null
    echo "conflict=$_ccn"
    rm -rf "$_cctmp" 2>/dev/null
    return 0
}

snapshot_lock_set() {
    _lid=$1
    _lsnap=$2
    _lval=$3
    valid_id "$_lid" || return 1
    case "$_lsnap" in ''|*[!A-Za-z0-9._-]*|.*) return 1 ;; esac
    _lsd="$SNAP_ROOT/$_lid/$_lsnap"
    [ -d "$_lsd" ] || return 1
    if [ "$_lval" = "1" ]; then
        : > "$_lsd/locked"
    else
        rm -f "$_lsd/locked"
    fi
    return 0
}

# 回滚模块到某个快照；关键模块需要第三个参数 confirm
# 第四个参数 delete_extra：1（默认）= 删除新版本新增的文件，完全回到快照；
#                        0 = 保留当前目录中快照没有的新文件，只覆盖快照里的文件。
rollback_module() {
    _rid=$1
    _rsnap=$2
    _rconfirm=${3:-}
    _rdelete_extra=${4:-1}
    valid_id "$_rid" || return 1
    case "$_rsnap" in
        ''|*[!A-Za-z0-9._-]*|.*) return 1 ;;
    esac
    _rsd="$SNAP_ROOT/$_rid/$_rsnap"
    [ -f "$_rsd/meta" ] && [ -d "$_rsd/module" ] || return 1
    # 校验快照内容，避免损坏/导入不完整快照被回滚上线
    _rsaved_sum=$(snapshot_meta_field "$_rsd" checksum)
    if [ -n "$_rsaved_sum" ]; then
        _rnow_sum=$(snapshot_checksum "$_rsd/module")
        if [ "$_rsaved_sum" != "$_rnow_sum" ]; then
            logonly "回滚 $_rid 失败：快照 $_rsnap 校验不匹配（meta=$_rsaved_sum now=$_rnow_sum）"
            return 1
        fi
    fi
    if is_critical "$_rid" && [ "$_rconfirm" != "confirm" ]; then
        logonly "回滚关键模块 $_rid 需要确认"
        return 2
    fi
    _rlive="$MODULES_DIR/$_rid"
    _rneed_mount=0
    if module_has_partition_dirs "$_rsd/module"; then
        _rneed_mount=1
    elif [ -d "$_rlive" ] && module_has_partition_dirs "$_rlive"; then
        _rneed_mount=1
    fi

    # 回滚前检查与其他模块的属性键 / 分区文件冲突或重复，并给出提示（不阻断回滚）
    _rconf=$(conflict_check "$_rid" "$_rsnap" 2>/dev/null)
    _rcn=$(printf '%s\n' "$_rconf" | sed -n 's/^conflict=//p' | head -n 1)
    case "$_rcn" in ''|*[!0-9]*) _rcn=0 ;; esac
    if [ "$_rcn" -gt 0 ]; then
        logonly "回滚 $_rid 到 $_rsnap 前发现 $_rcn 项与其他模块的冲突/重复："
        printf '%s\n' "$_rconf" | grep -E '^(prop|sysfile)\|' 2>/dev/null | while IFS= read -r _rcl; do
            logonly "  $_rcl"
        done
    fi

    # 回滚前也保存当前版本，防止回滚后还想退回
    # 同时保护要回滚到的快照，避免这次新建快照触发清理时把目标快照删掉
    if [ -d "$_rlive" ]; then
        _rprev_protect=${SNAPSHOT_PROTECT:-}
        SNAPSHOT_PROTECT="$SNAP_ROOT/$_rid/$_rsnap"
        export SNAPSHOT_PROTECT
        snapshot_create "$_rid" "$_rlive" "pre-rollback" 1 "pre-rollback" >/dev/null 2>&1 || true
        if [ -n "$_rprev_protect" ]; then
            SNAPSHOT_PROTECT=$_rprev_protect
            export SNAPSHOT_PROTECT
        else
            unset SNAPSHOT_PROTECT
        fi
    fi

    if [ "$_rdelete_extra" = "0" ] && [ -d "$_rlive" ]; then
        # 叠加回滚：把快照覆盖到当前模块目录，保留当前目录里快照没有的新文件
        if ! "$BB" cp -a "$_rsd/module/." "$_rlive/" 2>/dev/null; then
            return 1
        fi
    else
        _rtmp="$MODULES_DIR/.${_rid}.rollback.$$"
        rm -rf "$_rtmp" 2>/dev/null
        mkdir -p "$_rtmp" 2>/dev/null || return 1
        if ! "$BB" cp -a "$_rsd/module/." "$_rtmp/" 2>/dev/null; then
            rm -rf "$_rtmp" 2>/dev/null
            return 1
        fi
        _rtrash=""
        if [ -d "$_rlive" ]; then
            _rtrash="$TRASH_DIR/${_rid}.rollback.$(date +%s).$$"
            if ! "$BB" mv "$_rlive" "$_rtrash" 2>/dev/null; then
                rm -rf "$_rtmp" 2>/dev/null
                return 1
            fi
        fi
        if ! "$BB" mv "$_rtmp" "$_rlive" 2>/dev/null; then
            [ -n "$_rtrash" ] && "$BB" mv "$_rtrash" "$_rlive" 2>/dev/null
            rm -rf "$_rtmp" 2>/dev/null
            return 1
        fi
    fi
    # 禁用标记以快照为准，避免新版本的 disable 残留
    if [ -f "$_rsd/module/disable" ]; then
        : > "$_rlive/disable"
    else
        rm -f "$_rlive/disable" 2>/dev/null
    fi

    rm -rf "$UPDATE_DIR/$_rid" 2>/dev/null
    rm -f "$SKIP_DIR/$_rid" "$VERIFY_DIR/$_rid" "$STATE_DIR/$_rid.fail" "$STATE_DIR/$_rid.result" 2>/dev/null

    if [ -f "$_rlive/sepolicy.rule" ]; then
        "$KSUD" sepolicy apply "$_rlive/sepolicy.rule" >>"$LOG_FILE" 2>&1 || true
    fi
    restore_all_props "$_rid"
    load_props "$_rlive" "$_rid"
    _rmeta_changed=0
    if metamodule_mounted && { [ -d "$METAMODULE_DIR/mnt/$_rid" ] || module_has_partition_dirs "$_rlive"; }; then
        sync_meta_content "$_rid" "$_rlive" && _rmeta_changed=1
    fi
    if [ "$_rneed_mount" = "1" ] || [ "$_rmeta_changed" = "1" ]; then
        if [ ! -f "$NO_MOUNT_FILE" ] && [ -f "$METAMODULE_DIR/metamount.sh" ]; then
            metamount_remount || logonly "回滚 $_rid 后元模块重新挂载失败，需重启确认"
        fi
    fi
    if [ -f "$_rlive/service.sh" ]; then
        run_module_stage "$_rlive" service bg
    fi
    refresh_status
    logonly "已回滚 $_rid 到快照 $_rsnap"
    return 0
}

# 立即卸载模块（KernelSU 管理器写入 remove 标记后，不用重启就完成卸载）
hot_uninstall_module() {
    _ruid=$1
    valid_id "$_ruid" || return 1
    _rulive="$MODULES_DIR/$_ruid"
    _rustaged="$UPDATE_DIR/$_ruid"
    [ -f "$_rulive/remove" ] || [ -f "$_rustaged/remove" ] || return 0
    rm -f "$STATE_DIR/$_ruid.result" 2>/dev/null

    if [ "$_ruid" = "$MODULE_ID" ]; then
        say "跳过自身热卸载：重启后由 KernelSU 完成卸载"
        printf 'skip' > "$STATE_DIR/$_ruid.result"
        return 0
    fi

    if [ -d "$_rulive" ] && is_metamodule_dir "$_rulive"; then
        say "跳过元模块 $_ruid：需要重启后卸载"
        printf 'skip' > "$STATE_DIR/$_ruid.result"
        return 0
    fi

    _ru_part=0
    module_has_partition_dirs "$_rulive" && _ru_part=1
    [ -d "$METAMODULE_DIR/mnt/$_ruid" ] && _ru_part=1

    say "卸载模块：$_ruid"

    # 先执行元模块的 metauninstall.sh（与 KernelSU 开机清理顺序一致）
    if [ -f "$METAMODULE_DIR/metauninstall.sh" ] && [ ! -f "$METAMODULE_DIR/disable" ]; then
        say "  执行元模块 metauninstall.sh"
        (
            cd "$METAMODULE_DIR" || exit 1
            export MODDIR="$METAMODULE_DIR" KSU=true KSU_MODULE="$_ruid" ASH_STANDALONE=1
            export MODULE_ID="$_ruid" PATH="$PATH:$KSU_WORK_DIR/bin"
            "$BB" timeout 60 "$BB" sh metauninstall.sh </dev/null >>"$LOG_FILE" 2>&1
        ) || say "  ! metauninstall.sh 执行失败，继续删除模块"
    fi

    # 再执行模块自己的 uninstall.sh
    if [ -f "$_rulive/uninstall.sh" ]; then
        say "  执行 uninstall.sh"
        (
            cd "$_rulive" || exit 1
            export MODDIR="$_rulive" KSU=true KSU_MODULE="$_ruid" ASH_STANDALONE=1
            export PATH="$PATH:$KSU_WORK_DIR/bin"
            "$BB" timeout 60 "$BB" sh "$_rulive/uninstall.sh" </dev/null >>"$LOG_FILE" 2>&1
        ) || say "  ! uninstall.sh 执行失败，继续删除模块"
    fi

    # 还原该模块写入过的 system.prop 属性
    restore_all_props "$_ruid" 2>/dev/null

    # 删除模块目录与相关状态，管理器刷新后不再显示该模块
    rm -rf "$_rulive" "$_rustaged" 2>/dev/null
    rm -rf "$PROPS_DIR/$_ruid" "$SNAP_ROOT/$_ruid" "$METAMODULE_DIR/mnt/$_ruid" "$STATE_DIR/$_ruid.fail" "$STATE_DIR/$_ruid.result" \
        "$STATE_DIR/$_ruid.svcrc" "$STATE_DIR/$_ruid.svcpid" "$SKIP_DIR/$_ruid" "$VERIFY_DIR/$_ruid" 2>/dev/null
    if [ -f "$PENDING_BOOT" ]; then
        awk -v p="${_ruid}|" 'index($0, p) != 1' "$PENDING_BOOT" > "$PENDING_BOOT.tmp.$$" 2>/dev/null
        mv -f "$PENDING_BOOT.tmp.$$" "$PENDING_BOOT" 2>/dev/null
    fi
    if [ -f "$LAST_GOOD" ]; then
        awk -v p="${_ruid}|" 'index($0, p) != 1' "$LAST_GOOD" > "$LAST_GOOD.tmp.$$" 2>/dev/null
        mv -f "$LAST_GOOD.tmp.$$" "$LAST_GOOD" 2>/dev/null
    fi
    if [ "$_ru_part" = "1" ] && [ ! -f "$NO_MOUNT_FILE" ] && [ -f "$METAMODULE_DIR/metamount.sh" ]; then
        say "  含分区文件，重新执行元模块挂载"
        metamount_remount || say "  ! 元模块重新挂载失败，请在下次重启后确认"
    fi

    refresh_status
    logonly "已热卸载模块 $_ruid"
    notify "已卸载模块 $_ruid（无需重启）"
    say "  ✓ $_ruid 已卸载（无需重启）"
    printf 'ok' > "$STATE_DIR/$_ruid.result"
    return 0
}

reload_state_write() {
    {
        echo "state=$1"
        echo "done=$2"
        echo "total=$3"
        echo "current=$4"
        echo "message=$5"
        echo "updated=$(date +%s)"
    } > "$RELOAD_STATE" 2>/dev/null
}

# 让所有已启用的模块重新生效（不重启整机）
# 参数 zygote：强制在最后重启一次 Zygote（用于 Zygisk / LSPosed 等模块）
reload_all_modules() {
    _rz_force=${1:-}
    _rz_count=0
    _rz_zyg=0
    _rz_part=0
    _rz_total=0
    for _rcd in "$MODULES_DIR"/*; do
        [ -d "$_rcd" ] || continue
        _rcid=${_rcd##*/}
        [ "$_rcid" = "$MODULE_ID" ] && continue
        [ -f "$_rcd/module.prop" ] || continue
        [ -f "$_rcd/disable" ] && continue
        [ -f "$_rcd/remove" ] && continue
        is_metamodule_dir "$_rcd" && continue
        _rz_total=$((_rz_total + 1))
    done
    reload_state_write running 0 "$_rz_total" "" "开始重新生效"
    say "=== 全部重新生效 ==="
    for _rd in "$MODULES_DIR"/*; do
        [ -d "$_rd" ] || continue
        _rid=${_rd##*/}
        [ "$_rid" = "$MODULE_ID" ] && continue
        [ -f "$_rd/module.prop" ] || continue
        [ -f "$_rd/disable" ] && continue
        [ -f "$_rd/remove" ] && continue
        is_metamodule_dir "$_rd" && continue
        say "重新生效：$_rid"
        reload_state_write running "$_rz_count" "$_rz_total" "$_rid" "正在重新生效 $_rid"
        if [ -f "$_rd/sepolicy.rule" ]; then
            "$KSUD" sepolicy apply "$_rd/sepolicy.rule" >>"$LOG_FILE" 2>&1 ||                 say "  ! sepolicy.rule 加载失败"
        fi
        restore_removed_props "$_rd" "$_rid"
        load_props "$_rd" "$_rid"
        run_module_stage "$_rd" post-mount wait
        run_module_stage "$_rd" service bg
        run_module_stage "$_rd" boot-completed bg
        for _rzp in system vendor product system_ext odm oem; do
            [ -d "$_rd/$_rzp" ] && _rz_part=1
        done
        if is_zygote_module "$_rd"; then
            _rz_zyg=1
        fi
        _rz_count=$((_rz_count + 1))
        reload_state_write running "$_rz_count" "$_rz_total" "$_rid" "已完成 $_rid"
    done

    if [ "$_rz_part" = "1" ]; then
        reload_state_write running "$_rz_count" "$_rz_total" "" "正在重新挂载分区"
        if [ -f "$NO_MOUNT_FILE" ]; then
            say "含分区文件，但已关闭自动重挂载（$NO_MOUNT_FILE），相关模块需重启"
        elif [ -f "$METAMODULE_DIR/metamount.sh" ]; then
            say "重新执行元模块挂载"
            (
                export ASH_STANDALONE=1 KSU=true PATH="$PATH:$KSU_WORK_DIR/bin"
                "$BB" sh "$METAMODULE_DIR/metamount.sh" </dev/null >>"$LOG_FILE" 2>&1
            ) || say "  ! 元模块重新挂载失败，分区文件仍需重启"
        else
            say "  注意：含 system/ 等分区文件，未检测到 meta-overlayfs，相关模块需重启"
        fi
    fi

    if [ "$_rz_force" = "zygote" ] || { [ "$_rz_zyg" = "1" ] && [ -f "$AUTO_ZYGOTE_FILE" ]; }; then
        say "=== 自动重启 Zygote（应用界面会短暂重启） ==="
        reload_state_write done "$_rz_count" "$_rz_total" "" "正在重启 Zygote"
        notify "正在重启 Zygote，使注入类模块重新生效"
        /system/bin/setprop ctl.restart zygote >>"$LOG_FILE" 2>&1 ||                 "$KSUD" resetprop ctl.restart zygote >>"$LOG_FILE" 2>&1 ||                 say "  ! 重启 Zygote 失败，请手动重启"
    elif [ "$_rz_zyg" = "1" ]; then
        say "存在需要 Zygote 注入的模块；未开启自动重启 Zygote，注入类模块需重启 Zygote 后生效"
    fi

    refresh_status
    notify "已重新生效 $_rz_count 个模块"
    say "=== 全部重新生效完成：$_rz_count 个模块 ==="
    reload_state_write done "$_rz_count" "$_rz_total" "" "全部重新生效完成：$_rz_count 个模块"
    return 0
}

# ===== 服务脚本执行校验 =====
arm_verify() {
    _avid=$1
    _avsnap=${2:-}
    [ -f "$MODULES_DIR/$_avid/service.sh" ] || return 0
    _avtimeout=$SERVICE_TIMEOUT
    case "$_avtimeout" in ''|*[!0-9]*|0) _avtimeout=120 ;; esac
    mkdir -p "$VERIFY_DIR" 2>/dev/null
    _avdl=$(( $(date +%s) + _avtimeout ))
    printf '%s|%s|%s\n' "$_avdl" "$_avsnap" "$(read_boot_id)" > "$VERIFY_DIR/$_avid" 2>/dev/null
    logonly "服务检查：$_avid 将在执行后校验（超时 ${_avtimeout}s）"
}

verify_tick() {
    [ -d "$VERIFY_DIR" ] || return 0
    lock_active >/dev/null 2>&1 && return 0
    _vnow=$(date +%s)
    _vboot=$(read_boot_id 2>/dev/null)
    for _vf in "$VERIFY_DIR"/*; do
        [ -f "$_vf" ] || continue
        _vid=${_vf##*/}
        _vrcfile="$STATE_DIR/$_vid.svcrc"
        _vpidfile="$STATE_DIR/$_vid.svcpid"
        _vcontent=$(cat "$_vf" 2>/dev/null)
        _vdl=${_vcontent%%|*}
        _vrest=${_vcontent#*|}
        if [ "$_vrest" = "$_vcontent" ]; then
            _vsnap=""
            _vbid=""
        else
            _vsnap=${_vrest%%|*}
            _vbid=${_vrest#*|}
            [ "$_vbid" = "$_vrest" ] && _vbid=""
        fi
        case "$_vdl" in ''|*[!0-9]*) _vdl=$_vnow ;; esac
        # 旧格式或来自上一次开机的验证记录直接丢弃，避免重启后误回滚
        if [ -z "$_vbid" ] || { [ -n "$_vboot" ] && [ "$_vbid" != "$_vboot" ]; }; then
            rm -f "$_vf" "$_vrcfile" "$_vpidfile" 2>/dev/null
            continue
        fi
        if [ ! -d "$MODULES_DIR/$_vid" ] || [ -f "$MODULES_DIR/$_vid/disable" ]; then
            rm -f "$_vf" "$_vrcfile" "$_vpidfile" 2>/dev/null
            continue
        fi
        _vfail=""
        if [ -s "$_vrcfile" ]; then
            _vrc=$(cat "$_vrcfile" 2>/dev/null)
            case "$_vrc" in ''|*[!0-9]*) _vrc=1 ;; esac
            if [ "$_vrc" = "0" ]; then
                rm -f "$_vf" "$_vrcfile" "$_vpidfile" 2>/dev/null
                logonly "服务脚本已执行完成：$_vid"
                continue
            fi
            _vfail="服务脚本执行失败（退出码 $_vrc）"
        else
            _vpid=$(cat "$_vpidfile" 2>/dev/null)
            if [ -n "$_vpid" ] && kill -0 "$_vpid" 2>/dev/null; then
                _vcmd=$(tr '\0' ' ' < "/proc/$_vpid/cmdline" 2>/dev/null)
                case "$_vcmd" in
                    *service.sh*)
                        rm -f "$_vf" "$_vrcfile" "$_vpidfile" 2>/dev/null
                        logonly "服务脚本运行中：$_vid"
                        continue
                        ;;
                esac
            fi
            if [ "$_vnow" -lt "$_vdl" ]; then
                continue
            fi
            _vfail="服务启动超时"
        fi

        rm -f "$_vf" "$_vrcfile" "$_vpidfile" 2>/dev/null
        if is_critical "$_vid"; then
            logonly "关键模块 $_vid $_vfail，已跳过自动回滚"
            notify "关键模块 $_vid $_vfail，请手动检查"
            continue
        fi
        if [ -n "$_vsnap" ] && [ -f "$SNAP_ROOT/$_vid/$_vsnap/meta" ]; then
            if rollback_module "$_vid" "$_vsnap" auto >/dev/null 2>&1; then
                logonly "$_vfail，已回滚 $_vid 到快照 $_vsnap"
                record_error "$_vid" "$_vfail，已自动回滚到 $_vsnap"
                notify "模块 $_vid $_vfail，已回滚上一版"
            else
                : > "$MODULES_DIR/$_vid/disable"
                logonly "$_vfail 且回滚失败，已禁用 $_vid"
                record_error "$_vid" "$_vfail 且回滚失败，已禁用"
                notify "模块 $_vid $_vfail，回滚失败，已禁用"
            fi
        else
            : > "$MODULES_DIR/$_vid/disable"
            logonly "$_vfail 且无可用快照，已禁用 $_vid"
            record_error "$_vid" "$_vfail 且无可用快照，已禁用"
            notify "模块 $_vid $_vfail，已禁用"
        fi
    done
}

# ===== 开机失败兜底 =====
boot_get() {
    [ -f "$BOOT_STATE" ] || return 0
    sed -n "s/^$1=//p" "$BOOT_STATE" 2>/dev/null | head -n 1
}

write_boot_state() {
    {
        echo "state=$1"
        echo "boot_id=$2"
        echo "started=$3"
        echo "deadline=$4"
    } > "$BOOT_STATE" 2>/dev/null
}

read_boot_id() {
    cat /proc/sys/kernel/random/boot_id 2>/dev/null || awk '{print $1}' /proc/uptime 2>/dev/null
}

# ===== 神仙救砖 =====
rescue_state_write() {
    {
        echo "fail_streak=$1"
        echo "last_result=$2"
        echo "updated=$(date +%s)"
    } > "$RESCUE_STATE" 2>/dev/null
}

rescue_state_get() {
    [ -f "$RESCUE_STATE" ] || return 0
    sed -n "s/^$1=//p" "$RESCUE_STATE" 2>/dev/null | head -n 1
}

rescue_is_whitelisted() {
    _rwi=$1
    [ "$_rwi" = "$MODULE_ID" ] && return 0
    case " $RESCUE_WHITELIST " in
        *" $_rwi "*) return 0 ;;
    esac
    [ -f "$HELPER_DIR/rescue_whitelist" ] && grep -Fxq "$_rwi" "$HELPER_DIR/rescue_whitelist" 2>/dev/null
}

# 禁用所有非白名单模块；记录本次被救砖禁用的模块，方便之后一键恢复
rescue_disable_all() {
    _rsn=$1
    _rlist="$RESCUE_DISABLED_LIST.tmp.$$"
    if [ -f "$RESCUE_DISABLED_LIST" ]; then
        cp -f "$RESCUE_DISABLED_LIST" "$_rlist" 2>/dev/null
    else
        : > "$_rlist"
    fi
    _rcnt=0
    for _rsd in "$MODULES_DIR"/*; do
        [ -d "$_rsd" ] || continue
        [ -f "$_rsd/module.prop" ] || continue
        _rsid=${_rsd##*/}
        [ -f "$_rsd/remove" ] && continue
        if is_metamodule_dir "$_rsd"; then
            logonly "神仙救砖：跳过元模块 $_rsid（禁用元模块会导致 KernelSU 阻止安装其他模块）"
            continue
        fi
        rescue_is_whitelisted "$_rsid" && continue
        if [ ! -f "$_rsd/disable" ]; then
            : > "$_rsd/disable" 2>/dev/null
            _rcnt=$((_rcnt + 1))
            # 只记录本次由救砖实际禁用的模块；原本就被用户禁用的模块不能进恢复列表，
            # 否则点“一键恢复”会把用户手动禁用的模块也重新启用。
            if ! grep -Fxq "$_rsid" "$_rlist" 2>/dev/null; then
                printf '%s\n' "$_rsid" >> "$_rlist"
            fi
        fi
    done
    mv -f "$_rlist" "$RESCUE_DISABLED_LIST" 2>/dev/null
    logonly "神仙救砖：已禁用 $_rcnt 个非白名单模块（$_rsn）"
    refresh_status
    return 0
}

# 修复旧版本救砖误把元模块禁用的问题：只恢复救砖记录里由本模块禁用的元模块
rescue_repair_metamodule() {
    [ -f "$RESCUE_DISABLED_LIST" ] || return 0
    _rrtmp="$RESCUE_DISABLED_LIST.tmp.$$"
    : > "$_rrtmp"
    while IFS= read -r _rrid; do
        [ -n "$_rrid" ] || continue
        _rrd="$MODULES_DIR/$_rrid"
        if [ -d "$_rrd" ] && is_metamodule_dir "$_rrd"; then
            if [ -f "$_rrd/disable" ]; then
                rm -f "$_rrd/disable" 2>/dev/null
                logonly "修复：恢复元模块 $_rrid 的启用状态，避免 KernelSU 阻止其他模块安装"
                notify "已恢复元模块 $_rrid，模块安装不再被阻止"
            fi
        else
            printf '%s\n' "$_rrid" >> "$_rrtmp"
        fi
    done < "$RESCUE_DISABLED_LIST"
    mv -f "$_rrtmp" "$RESCUE_DISABLED_LIST" 2>/dev/null
    [ -s "$RESCUE_DISABLED_LIST" ] || rm -f "$RESCUE_DISABLED_LIST" 2>/dev/null
    return 0
}

rescue_restore_disabled() {
    [ -f "$RESCUE_DISABLED_LIST" ] || return 0
    _rrcnt=0
    while IFS= read -r _rrid; do
        [ -n "$_rrid" ] || continue
        valid_id "$_rrid" || continue
        _rrd="$MODULES_DIR/$_rrid"
        [ -d "$_rrd" ] || continue
        [ -f "$_rrd/remove" ] && continue
        if [ -f "$_rrd/disable" ]; then
            rm -f "$_rrd/disable" 2>/dev/null && _rrcnt=$((_rrcnt + 1))
        fi
    done < "$RESCUE_DISABLED_LIST"
    rm -f "$RESCUE_DISABLED_LIST" 2>/dev/null
    logonly "神仙救砖：已恢复 $_rrcnt 个被救砖禁用的模块"
    refresh_status
    return 0
}

mark_boot_ok() {
    _tmp="$LAST_GOOD.tmp.$$"
    : > "$_tmp"
    for _bm in "$MODULES_DIR"/*; do
        [ -d "$_bm" ] || continue
        [ -f "$_bm/module.prop" ] || continue
        _bmid=${_bm##*/}
        _bmver=$(module_prop_val "$_bm" version)
        _bmvc=$(module_prop_val "$_bm" versionCode)
        echo "${_bmid}|${_bmver}|${_bmvc}" >> "$_tmp"
    done
    mv -f "$_tmp" "$LAST_GOOD" 2>/dev/null
    rm -f "$PENDING_BOOT" 2>/dev/null
    rescue_state_write 0 ok
    logonly "开机完成：已记录上次成功启动的模块清单（$(wc -l < "$LAST_GOOD" 2>/dev/null) 个）"
}

# 启动时调用：service.sh 通过 HOTINSTALL_BOOT=1 传入
boot_init() {
    _bnid=$(read_boot_id)
    _bnow=$(date +%s)
    _btimeout=$BOOT_TIMEOUT
    case "$_btimeout" in ''|*[!0-9]*|0) _btimeout=180 ;; esac
    if [ "${HOTINSTALL_BOOT:-0}" = "1" ]; then
        _bst=$(boot_get state)
        _boldid=$(boot_get boot_id)
        if [ "$_boldid" != "$_bnid" ]; then
            # 进入一次新的开机：根据上次开机结果累计连续失败次数
            _rfail=$(rescue_state_get fail_streak)
            case "$_rfail" in ''|*[!0-9]*) _rfail=0 ;; esac
            case "$_bst" in
                waiting|failed)
                    _rfail=$((_rfail + 1))
                    logonly "检测到上次开机未正常完成（连续第 $_rfail 次）"
                    ;;
                *)
                    _rfail=0
                    ;;
            esac
            _rlim=$RESCUE_FAIL_LIMIT
            case "$_rlim" in ''|*[!0-9]*|0) _rlim=3 ;; esac
            if [ "$_rfail" -ge "$_rlim" ]; then
                logonly "连续开机失败 $_rfail 次，触发神仙救砖"
                rescue_disable_all "连续开机失败 $_rfail 次"
                rescue_state_write 0 rescued
                notify "连续开机失败，已自动禁用问题模块（神仙救砖），请重启"
            else
                rescue_state_write "$_rfail" waiting
            fi
            write_boot_state waiting "$_bnid" "$_bnow" $((_bnow + _btimeout))
            logonly "开机监控已启动：等待 sys.boot_completed（超时 ${_btimeout}s）"
        fi
        if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
            if [ "$(boot_get state)" = "waiting" ]; then
                write_boot_state ok "$_bnid" "$_bnow" "$_bnow"
                mark_boot_ok
            fi
        fi
    else
        # 运行时启动守护进程：不建立开机超时监控，也不清空待验证的 boot 列表
        if [ ! -f "$BOOT_STATE" ]; then
            write_boot_state ok "$_bnid" "$_bnow" "$_bnow"
        fi
    fi
}

boot_tick() {
    [ "$(boot_get state)" = "waiting" ] || return 0
    lock_active >/dev/null 2>&1 && return 0
    _bnow=$(date +%s)
    if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
        write_boot_state ok "$(boot_get boot_id)" "$(boot_get started)" "$_bnow"
        mark_boot_ok
        return 0
    fi
    _bdl=$(boot_get deadline)
    case "$_bdl" in ''|*[!0-9]*) _bdl=0 ;; esac
    [ "$_bnow" -lt "$_bdl" ] && return 0

    write_boot_state failed "$(boot_get boot_id)" "$(boot_get started)" "$_bdl"
    _curfail=$(rescue_state_get fail_streak)
    case "$_curfail" in ''|*[!0-9]*) _curfail=0 ;; esac
    rescue_state_write "$_curfail" failed
    _bhandled=0
    if [ -f "$PENDING_BOOT" ]; then
        while IFS='|' read -r _lbid _lbsnap; do
            [ -n "$_lbid" ] || continue
            valid_id "$_lbid" || continue
            [ -d "$MODULES_DIR/$_lbid" ] || continue
            _bhandled=$((_bhandled + 1))
            if is_critical "$_lbid"; then
                logonly "开机超时，变更模块 $_lbid 是关键模块，已跳过自动回滚"
                notify "开机超时；关键模块 $_lbid 未自动回滚，请手动检查并重启"
            elif [ -n "$_lbsnap" ] && [ -f "$SNAP_ROOT/$_lbid/$_lbsnap/meta" ] && \
                 rollback_module "$_lbid" "$_lbsnap" auto >/dev/null 2>&1; then
                logonly "开机超时，已回滚最近变更模块 $_lbid 到快照 $_lbsnap"
                record_error "$_lbid" "开机超时，已自动回滚到 $_lbsnap"
                notify "开机超时，已回滚模块 $_lbid，请重启手机"
            else
                : > "$MODULES_DIR/$_lbid/disable"
                logonly "开机超时且无可用快照，已禁用 $_lbid"
                record_error "$_lbid" "开机超时且无可用快照，已禁用"
                notify "开机超时，已禁用模块 $_lbid，请重启手机"
            fi
        done < "$PENDING_BOOT"
    fi
    if [ "$_bhandled" = "0" ]; then
        logonly "开机超时，没有可回滚的最近变更模块"
        notify "开机超时，未找到可回滚的模块"
    fi
}

# ===== 快照导出 / 导入 =====
_pack_export() {
    _pwork=$1
    _pbase=$2
    shift 2
    [ "$#" -gt 0 ] || return 1
    mkdir -p "$EXPORT_DIR" "$MODULE_DIR/webroot/export" 2>/dev/null
    _pext=zip
    _pfile="$EXPORT_DIR/$_pbase.zip"
    rm -f "$_pfile" 2>/dev/null
    ( cd "$_pwork" && "$BB" zip -r -q "$_pfile" "$@" ) 2>/dev/null
    if [ ! -s "$_pfile" ]; then
        _pext=tar.gz
        rm -f "$_pfile" 2>/dev/null
        _pfile="$EXPORT_DIR/$_pbase.tar.gz"
        ( cd "$_pwork" && "$BB" tar -czf "$_pfile" "$@" ) 2>/dev/null || return 1
    fi
    [ -s "$_pfile" ] || return 1
    _pweb="$MODULE_DIR/webroot/export/$_pbase.$_pext"
    if ! cp -f "$_pfile" "$_pweb" 2>/dev/null; then
        rm -f "$_pfile" 2>/dev/null
        return 1
    fi
    _psize=$(dir_kb "$_pweb")
    rm -f "$_pfile" 2>/dev/null
    chmod 644 "$_pweb" 2>/dev/null
    _pn=0
    for _po in $(ls -1t "$MODULE_DIR/webroot/export" 2>/dev/null); do
        _pn=$((_pn + 1))
        [ "$_pn" -gt 8 ] && rm -f "$MODULE_DIR/webroot/export/$_po" 2>/dev/null
    done
    echo "url=export/$_pbase.$_pext"
    echo "name=$_pbase.$_pext"
    echo "file=$_pweb"
    echo "size_kb=$_psize"
    return 0
}

export_snapshots() {
    _etarget=$1
    if [ "$_etarget" = "all" ]; then
        _elist=""
        for _ed in "$SNAP_ROOT"/*; do
            [ -d "$_ed" ] || continue
            _elist="$_elist ${_ed##*/}"
        done
        [ -n "$_elist" ] || return 1
        _pbase="SSQ-hotinstall-snapshots-all-$(date +%Y%m%d-%H%M%S)"
        # shellcheck disable=SC2086
        _pack_export "$SNAP_ROOT" "$_pbase" $_elist
        return $?
    fi
    valid_id "$_etarget" || return 1
    [ -d "$SNAP_ROOT/$_etarget" ] || return 1
    _pbase="SSQ-hotinstall-snapshots-${_etarget}-$(date +%Y%m%d-%H%M%S)"
    _pack_export "$SNAP_ROOT" "$_pbase" "$_etarget"
}

export_snapshot() {
    _esid=$1
    _essnap=$2
    valid_id "$_esid" || return 1
    case "$_essnap" in ''|*[!A-Za-z0-9._-]*|.*) return 1 ;; esac
    [ -f "$SNAP_ROOT/$_esid/$_essnap/meta" ] || return 1
    _eswork="$HELPER_DIR/tmp/export.$$"
    rm -rf "$_eswork" 2>/dev/null
    mkdir -p "$_eswork/$_esid" 2>/dev/null || return 1
    if ! "$BB" cp -a "$SNAP_ROOT/$_esid/$_essnap" "$_eswork/$_esid/$_essnap" 2>/dev/null; then
        rm -rf "$_eswork"
        return 1
    fi
    _pbase="SSQ-hotinstall-snapshot-${_esid}-${_essnap}"
    _pack_export "$_eswork" "$_pbase" "$_esid"
    _erc=$?
    rm -rf "$_eswork" 2>/dev/null
    return $_erc
}

import_archive() {
    _ipath=$1
    [ -f "$_ipath" ] || { echo "error=missing_file"; return 1; }
    _itmp="$HELPER_DIR/tmp/import.$$"
    rm -rf "$_itmp" 2>/dev/null
    mkdir -p "$_itmp" 2>/dev/null || { echo "error=tmp"; return 1; }
    # 拒绝包含绝对路径或 .. 路径穿越的归档，防止解压写到快照目录之外
    _iunsafe=0
    case "$_ipath" in
        *.tar.gz|*.tgz)
            if "$BB" tar -tzf "$_ipath" 2>/dev/null | grep -Eq '^/|/(\.\.)(/|$)|^\.\.(/|$)'; then
                _iunsafe=1
            fi
            ;;
        *)
            if "$BB" unzip -l "$_ipath" 2>/dev/null | tail -n +4 | grep -Eq '(^|[[:space:]])/|\.\./|/\.\.(/|$)'; then
                _iunsafe=1
            fi
            ;;
    esac
    if [ "$_iunsafe" = "1" ]; then
        rm -rf "$_itmp"
        echo "error=bad_archive"
        return 1
    fi
    case "$_ipath" in
        *.tar.gz|*.tgz)
            "$BB" tar -xzf "$_ipath" -C "$_itmp" 2>/dev/null || { rm -rf "$_itmp"; echo "error=extract"; return 1; }
            ;;
        *)
            if ! ( cd "$_itmp" && "$BB" unzip -o -q "$_ipath" ) 2>/dev/null; then
                if ! "$BB" tar -xzf "$_ipath" -C "$_itmp" 2>/dev/null; then
                    rm -rf "$_itmp"
                    echo "error=extract"
                    return 1
                fi
            fi
            ;;
    esac
    _imeta=$(find "$_itmp" -type f -name meta 2>/dev/null | head -n 1)
    if [ -z "$_imeta" ]; then
        rm -rf "$_itmp" 2>/dev/null
        echo "error=no_snapshots"
        return 1
    fi
    # meta 位于 <root>/<id>/<snap>/meta，root 向上三级
    _isnapdir=$(dirname "$_imeta")
    _iiddir=$(dirname "$_isnapdir")
    _iroot=$(dirname "$_iiddir")

    _imported=0
    _skipped=0
    for _imd in "$_iroot"/*; do
        [ -d "$_imd" ] || continue
        _iid=${_imd##*/}
        valid_id "$_iid" || continue
        for _isd in "$_imd"/*; do
            [ -d "$_isd" ] || continue
            [ -f "$_isd/meta" ] || continue
            _isnap=${_isd##*/}
            case "$_isnap" in ''|*[!A-Za-z0-9._-]*|.*) _skipped=$((_skipped + 1)); continue ;; esac
            mkdir -p "$SNAP_ROOT/$_iid" 2>/dev/null
            _idest="$SNAP_ROOT/$_iid/$_isnap"
            _isuffix=1
            while [ -e "$_idest" ]; do
                _idest="$SNAP_ROOT/$_iid/${_isnap}-imported"
                [ -e "$_idest" ] && _idest="$SNAP_ROOT/$_iid/${_isnap}-imported${_isuffix}"
                _isuffix=$((_isuffix + 1))
            done
            _iok=1
            _isum=$(snapshot_meta_field "$_isd" checksum)
            if [ -n "$_isum" ]; then
                _icur=$(snapshot_checksum "$_isd/module")
                [ "$_isum" = "$_icur" ] || _iok=0
            fi
            if [ "$_iok" != "1" ]; then
                _skipped=$((_skipped + 1))
                continue
            fi
            if mkdir -p "$_idest" 2>/dev/null && "$BB" cp -a "$_isd/." "$_idest/" 2>/dev/null; then
                _imported=$((_imported + 1))
            else
                rm -rf "$_idest" 2>/dev/null
                _skipped=$((_skipped + 1))
            fi
        done
    done
    rm -rf "$_itmp" 2>/dev/null
    if [ "$_imported" = "0" ]; then
        echo "error=no_snapshots"
        return 1
    fi
    snapshot_prune >/dev/null 2>&1
    echo "imported=$_imported"
    echo "skipped=$_skipped"
    return 0
}
