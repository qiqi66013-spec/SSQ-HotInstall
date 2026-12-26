#!/system/bin/sh
# 供 KernelSU WebUI 调用的小工具：状态、快照、回滚、导入导出、日志等
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"

rescue_repair_metamodule

clean_field() {
    printf '%s' "$1" | tr -d '\r\n|'
}

_b64_tag() {
    printf '%s' "$1" | "$BB" base64 -d 2>/dev/null | tr -d '\r\n'
}

_acquire_or_busy() {
    if ! lock_acquire; then
        echo "error=busy"
        exit 1
    fi
    trap 'lock_release' EXIT
}

emit_pending() {
    for _d in "$UPDATE_DIR"/*; do
        [ -d "$_d" ] || continue
        _id=${_d##*/}
        [ "$_id" = "$MODULE_ID" ] && continue
        is_metamodule_dir "$_d" && continue
        valid_id "$_id" || continue
        if [ -f "$SKIP_DIR/$_id" ]; then _skip=1; else _skip=0; fi
        echo "$_id|$_skip"
    done
}

emit_skip() {
    for _f in "$SKIP_DIR"/*; do
        [ -f "$_f" ] && echo "${_f##*/}"
    done
}

emit_meta_status() {
    metamodule_status
    _ems_lsp=0
    _ems_lspver=""
    if [ -d "$ADB_DIR/lspd" ] || [ -d "$MODULES_DIR/zygisk_lsposed" ]; then
        _ems_lsp=1
    fi
    if [ -f "$MODULES_DIR/zygisk_lsposed/module.prop" ]; then
        _ems_lspver=$(module_prop_val "$MODULES_DIR/zygisk_lsposed" version)
    fi
    echo "lsp_enabled=$_ems_lsp"
    echo "lsp_version=$_ems_lspver"
    _ems_t=""
    if [ -f "$LSP_TARGETS_FILE" ]; then
        _ems_t=$(tr '\n' ',' < "$LSP_TARGETS_FILE" 2>/dev/null)
        _ems_t=${_ems_t%,}
    fi
    echo "targets=$_ems_t"
    _ems_b=0
    [ -f "$META_ZIP" ] && _ems_b=1
    echo "bundle=$_ems_b"
}

run_metamount_ns() {
    [ -f "$NO_MOUNT_FILE" ] && return 0
    [ -f "$METAMODULE_DIR/metamount.sh" ] || return 1
    if [ -x /system/bin/nsenter ] && /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
        /system/bin/nsenter -t 1 -m -- "$BB" sh "$METAMODULE_DIR/metamount.sh" </dev/null >>"$LOG_FILE" 2>&1
    else
        metamount_remount
    fi
}

emit_storage() {
    _stot=0
    for _sm in "$SNAP_ROOT"/*; do
        [ -d "$_sm" ] || continue
        _esid=${_sm##*/}
        _sk=0
        _sc=0
        for _ss in "$_sm"/*; do
            [ -d "$_ss" ] || continue
            _sc=$((_sc + 1))
            _skz=$(snapshot_meta_field "$_ss" size_kb)
            case "$_skz" in ''|*[!0-9]*) _skz=0 ;; esac
            _sk=$((_sk + _skz))
        done
        _stot=$((_stot + _sk))
        echo "module|$_esid|$_sc|$_sk"
    done
    echo "total|$_stot"
    echo "limits|$SNAP_KEEP|$SNAP_MAX_MB"
}

snapshot_overview() {
    for _od in "$MODULES_DIR"/*; do
        [ -d "$_od" ] || continue
        _oid=${_od##*/}
        [ "$_oid" = "$MODULE_ID" ] && continue
        [ -f "$_od/module.prop" ] || continue
        _oname=$(clean_field "$(module_prop_val "$_od" name)")
        _over=$(clean_field "$(module_prop_val "$_od" version)")
        _ocrit=0
        is_critical "$_oid" && _ocrit=1
        _oblk=0
        is_snapshot_blacklisted "$_oid" && _oblk=1
        _ocnt=0
        _osize=0
        if [ -d "$SNAP_ROOT/$_oid" ]; then
            for _os in "$SNAP_ROOT/$_oid"/*; do
                [ -d "$_os" ] || continue
                _ocnt=$((_ocnt + 1))
                _osz=$(snapshot_meta_field "$_os" size_kb)
                case "$_osz" in ''|*[!0-9]*) _osz=0 ;; esac
                _osize=$((_osize + _osz))
            done
        fi
        echo "module|$_oid|$_oname|$_over|$_ocnt|$_osize|$_ocrit|$_oblk"
        [ -d "$SNAP_ROOT/$_oid" ] || continue
        for _os in $(ls -1r "$SNAP_ROOT/$_oid" 2>/dev/null); do
            _osd="$SNAP_ROOT/$_oid/$_os"
            [ -d "$_osd" ] || continue
            _over2=$(clean_field "$(snapshot_meta_field "$_osd" version)")
            _ocreated=$(snapshot_meta_field "$_osd" created)
            _osz=$(snapshot_meta_field "$_osd" size_kb)
            _osum=$(snapshot_meta_field "$_osd" checksum)
            _olock=0
            [ -f "$_osd/locked" ] && _olock=1
            _otag=""
            [ -f "$_osd/tag" ] && _otag=$(clean_field "$(cat "$_osd/tag" 2>/dev/null)")
            echo "snap|$_oid|$_os|$_over2|$_ocreated|$_osz|$_olock|$_otag|$_osum"
        done
    done
}

compare_snapshots() {
    _cmid=$1
    _cma=$2
    _cmb=$3
    valid_id "$_cmid" || { echo "error=bad_id"; return 1; }
    for _cmx in "$_cma" "$_cmb"; do
        case "$_cmx" in ''|*[!A-Za-z0-9._-]*|.*) echo "error=bad_snapshot"; return 1 ;; esac
    done
    _cma_dir="$SNAP_ROOT/$_cmid/$_cma/module"
    _cmb_dir="$SNAP_ROOT/$_cmid/$_cmb/module"
    [ -d "$_cma_dir" ] && [ -d "$_cmb_dir" ] || { echo "error=missing"; return 1; }
    echo "version_a=$(snapshot_meta_field "$SNAP_ROOT/$_cmid/$_cma" version)"
    echo "version_b=$(snapshot_meta_field "$SNAP_ROOT/$_cmid/$_cmb" version)"
    echo "size_a=$(dir_kb "$_cma_dir")"
    echo "size_b=$(dir_kb "$_cmb_dir")"
    _cmtmp="$HELPER_DIR/tmp/cmp.$$"
    rm -rf "$_cmtmp" 2>/dev/null
    mkdir -p "$_cmtmp" 2>/dev/null || return 1
    ( cd "$_cma_dir" && "$BB" find . -type f 2>/dev/null | while IFS= read -r _cf; do
        _cs=$("$BB" sha256sum "$_cf" 2>/dev/null | cut -d' ' -f1)
        _cz=$("$BB" stat -c %s "$_cf" 2>/dev/null)
        case "$_cz" in ''|*[!0-9]*) _cz=0 ;; esac
        printf '%s\t%s\t%s\n' "$_cf" "$_cs" "$_cz"
      done | "$BB" sort ) > "$_cmtmp/a"
    ( cd "$_cmb_dir" && "$BB" find . -type f 2>/dev/null | while IFS= read -r _cf; do
        _cs=$("$BB" sha256sum "$_cf" 2>/dev/null | cut -d' ' -f1)
        _cz=$("$BB" stat -c %s "$_cf" 2>/dev/null)
        case "$_cz" in ''|*[!0-9]*) _cz=0 ;; esac
        printf '%s\t%s\t%s\n' "$_cf" "$_cs" "$_cz"
      done | "$BB" sort ) > "$_cmtmp/b"
    awk -F'\t' '
        NR==FNR { a[$1]=$2; asz[$1]=$3; next }
        { b[$1]=$2; bsz[$1]=$3 }
        END {
            for (p in b) if (!(p in a)) print "added\t" p "\t" bsz[p]
            for (p in a) if (!(p in b)) print "deleted\t" p "\t" asz[p]
            for (p in a) if ((p in b) && a[p] != b[p]) print "changed\t" p "\t" asz[p] "\t" bsz[p]
        }' "$_cmtmp/a" "$_cmtmp/b" | "$BB" sort -k2
    rm -rf "$_cmtmp" 2>/dev/null
    return 0
}

cmd=${1:-}

case "$cmd" in
    status)
        refresh_status
        cat "$STATUS_FILE" 2>/dev/null
        ;;
    page)
        # WebUI 一次调用取回全部首页数据，避免 6 次独立进程/重复解析 common.sh
        refresh_status
        echo "@@STATUS"
        cat "$STATUS_FILE" 2>/dev/null
        echo "@@PENDING"
        emit_pending
        echo "@@SKIP"
        emit_skip
        echo "@@OVERVIEW"
        snapshot_overview
        echo "@@STORAGE"
        emit_storage
        echo "@@UPDATE"
        if [ -f "$UPDATE_RESULT" ]; then
            cat "$UPDATE_RESULT" 2>/dev/null
            echo
        else
            echo "idle"
        fi
        echo "@@META"
        emit_meta_status
        echo "@@END"
        ;;
    pending)
        emit_pending
        ;;
    skip-list)
        emit_skip
        ;;
    add-skip)
        _id=${2:-}
        valid_id "$_id" || { echo "invalid id"; exit 1; }
        : > "$SKIP_DIR/$_id"
        echo "ok"
        ;;
    del-skip)
        _id=${2:-}
        valid_id "$_id" || { echo "invalid id"; exit 1; }
        rm -f "$SKIP_DIR/$_id"
        echo "ok"
        ;;
    apply)
        "$BB" sh "$MODULE_DIR/bin/hot_apply.sh" >/dev/null 2>&1
        echo "rc=$?"
        ;;
    uninstall)
        _uid=${2:-}
        _uconfirm=${3:-}
        valid_id "$_uid" || { echo "error=bad_id"; exit 1; }
        [ "$_uid" = "$MODULE_ID" ] && { echo "error=self"; exit 1; }
        [ -d "$MODULES_DIR/$_uid" ] || { echo "error=missing"; exit 1; }
        is_metamodule_dir "$MODULES_DIR/$_uid" && { echo "error=metamodule"; exit 1; }
        if is_critical "$_uid" && [ "$_uconfirm" != "confirm" ]; then
            echo "error=confirm_required"
            exit 1
        fi
        _acquire_or_busy
        : > "$MODULES_DIR/$_uid/remove" 2>/dev/null
        hot_uninstall_module "$_uid" >/dev/null 2>&1
        _urc=$?
        rm -f "$STATE_DIR/$_uid.result" 2>/dev/null
        lock_release
        echo "rc=$_urc"
        ;;
    reload-all)
        if lock_active || reload_lock_active; then
            echo "busy"
            exit 0
        fi
        rm -f "$RELOAD_STATE" 2>/dev/null
        "$BB" setsid "$BB" sh "$MODULE_DIR/bin/reload_worker.sh" "${2:-}" </dev/null >/dev/null 2>&1 &
        echo "ok"
        ;;
    reload-status)
        if [ -f "$RELOAD_STATE" ]; then
            cat "$RELOAD_STATE" 2>/dev/null
        else
            echo "state=idle"
        fi
        ;;
    start)
        "$BB" sh "$MODULE_DIR/bin/start_daemon.sh" >/dev/null 2>&1
        if daemon_running; then
            echo "ok"
        else
            echo "error=start_failed"
        fi
        ;;
    stop)
        _p=""
        [ -f "$PID_FILE" ] && _p=$(cat "$PID_FILE" 2>/dev/null)
        if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null; then
            _pcmd=$(tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null)
            case "$_pcmd" in
                *"$MODULE_DIR/bin/daemon.sh"*)
                    kill "$_p" 2>/dev/null
                    _sw=0
                    while [ "$_sw" -lt 20 ] && kill -0 "$_p" 2>/dev/null; do
                        sleep 0.1
                        _sw=$((_sw + 1))
                    done
                    ;;
            esac
        fi
        if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null; then
            echo "error=stop_failed"
        else
            rm -f "$PID_FILE" 2>/dev/null
            refresh_status
            echo "ok"
        fi
        ;;
    set-auto)
        case "${2:-}" in
            1) rm -f "$NO_AUTO_FILE" ;;
            0) : > "$NO_AUTO_FILE" ;;
            *) echo "bad value"; exit 1 ;;
        esac
        refresh_status
        echo "ok"
        ;;
    set-zygote)
        case "${2:-}" in
            1) : > "$AUTO_ZYGOTE_FILE" ;;
            0) rm -f "$AUTO_ZYGOTE_FILE" ;;
            *) echo "bad value"; exit 1 ;;
        esac
        refresh_status
        echo "ok"
        ;;
    set-auto-update)
        case "${2:-}" in
            1) : > "$AUTO_UPDATE_FILE" ;;
            0) rm -f "$AUTO_UPDATE_FILE" ;;
            *) echo "bad value"; exit 1 ;;
        esac
        refresh_status
        echo "ok"
        ;;
    auto-update)
        if ! update_lock_active; then
            rm -f "$UPDATE_RESULT" 2>/dev/null
            "$BB" setsid "$BB" sh "$MODULE_DIR/bin/update_worker.sh" auto </dev/null >/dev/null 2>&1 &
        fi
        echo "ok"
        ;;
    check-update)
        if ! update_lock_active; then
            rm -f "$UPDATE_RESULT" 2>/dev/null
            "$BB" setsid "$BB" sh "$MODULE_DIR/bin/update_worker.sh" check </dev/null >/dev/null 2>&1 &
        fi
        echo "ok"
        ;;
    update-status)
        if [ -f "$UPDATE_RESULT" ]; then
            cat "$UPDATE_RESULT" 2>/dev/null
        else
            echo "idle"
        fi
        ;;
    rescue-now)
        _acquire_or_busy
        rescue_disable_all "手动一键救砖"
        _rsf=$(rescue_state_get fail_streak)
        case "$_rsf" in ''|*[!0-9]*) _rsf=0 ;; esac
        rescue_state_write 0 "rescued"
        refresh_status
        echo "ok"
        ;;
    rescue-restore)
        _acquire_or_busy
        rescue_restore_disabled
        _rsf=$(rescue_state_get fail_streak)
        case "$_rsf" in ''|*[!0-9]*) _rsf=0 ;; esac
        rescue_state_write "$_rsf" "restored"
        refresh_status
        echo "ok"
        ;;
    rescue-reset)
        rescue_state_write 0 "reset"
        refresh_status
        echo "ok"
        ;;
    log)
        tail -n 120 "$LOG_FILE" 2>/dev/null
        ;;
    clear-log)
        : > "$LOG_FILE"
        echo "ok"
        ;;
    selfcheck)
        selfcheck
        ;;
    version)
        echo "$MODULE_VERSION"
        ;;

    # ===== 快照 / 回滚 =====
    snapshot-overview)
        snapshot_overview
        ;;
    snapshot-create)
        _acquire_or_busy
        _sid=${2:-}
        valid_id "$_sid" || { echo "error=bad_id"; exit 1; }
        [ -d "$MODULES_DIR/$_sid" ] || { echo "error=missing_module"; exit 1; }
        _stag=""
        [ -n "${3:-}" ] && _stag=$(_b64_tag "$3")
        _sid_new=$(snapshot_create "$_sid" "$MODULES_DIR/$_sid" "$_stag" 0 "manual" 2>/dev/null)
        if [ -n "$_sid_new" ]; then
            echo "snapshot=$_sid_new"
        else
            echo "error=create_failed"
            exit 1
        fi
        ;;
    snapshot-delete)
        _acquire_or_busy
        _sid=${2:-}
        _ssnap=${3:-}
        valid_id "$_sid" || { echo "error=bad_id"; exit 1; }
        case "$_ssnap" in ''|*[!A-Za-z0-9._-]*|.*) echo "error=bad_snapshot"; exit 1 ;; esac
        _ssd="$SNAP_ROOT/$_sid/$_ssnap"
        [ -d "$_ssd" ] || { echo "error=missing"; exit 1; }
        [ -f "$_ssd/locked" ] && { echo "error=locked"; exit 1; }
        rm -rf "$_ssd" 2>/dev/null
        rmdir "$SNAP_ROOT/$_sid" 2>/dev/null || true
        echo "ok"
        ;;
    snapshot-lock)
        _acquire_or_busy
        _sid=${2:-}
        _ssnap=${3:-}
        _sval=${4:-}
        snapshot_lock_set "$_sid" "$_ssnap" "$_sval" || { echo "error=lock_failed"; exit 1; }
        echo "ok"
        ;;
    snapshot-tag)
        _acquire_or_busy
        _sid=${2:-}
        _ssnap=${3:-}
        valid_id "$_sid" || { echo "error=bad_id"; exit 1; }
        case "$_ssnap" in ''|*[!A-Za-z0-9._-]*|.*) echo "error=bad_snapshot"; exit 1 ;; esac
        _ssd="$SNAP_ROOT/$_sid/$_ssnap"
        [ -d "$_ssd" ] || { echo "error=missing"; exit 1; }
        _stag=""
        [ -n "${4:-}" ] && _stag=$(_b64_tag "$4")
        printf '%s' "$_stag" > "$_ssd/tag" 2>/dev/null
        echo "ok"
        ;;
    rollback)
        _acquire_or_busy
        _sid=${2:-}
        _ssnap=${3:-}
        _sconfirm=${4:-}
        _sclean=${5:-1}
        rollback_module "$_sid" "$_ssnap" "$_sconfirm" "$_sclean" >/dev/null 2>&1
        _rrc=$?
        lock_release
        echo "rc=$_rrc"
        ;;
    conflict-check)
        conflict_check "${2:-}" "${3:-}"
        ;;
    compare)
        compare_snapshots "${2:-}" "${3:-}" "${4:-}"
        ;;
    storage)
        emit_storage
        ;;
    meta-status)
        emit_meta_status
        ;;
    meta-install)
        _acquire_or_busy
        [ -f "$META_ZIP" ] || { echo "error=bundle_missing"; exit 1; }
        if [ -f "$METAMODULE_DIR/metamount.sh" ]; then
            echo "ok"
            exit 0
        fi
        if [ -d "$UPDATE_DIR/meta-overlayfs" ] || [ -d "$MODULES_DIR/meta-overlayfs" ]; then
            echo "installed_pending"
            exit 0
        fi
        for _md in "$MODULES_DIR"/* "$UPDATE_DIR"/*; do
            [ -d "$_md" ] || continue
            if is_metamodule_dir "$_md"; then
                echo "error=already_installed"
                exit 0
            fi
        done
        _mi_out=""
        if [ -x /system/bin/nsenter ] && /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
            _mi_out=$(/system/bin/nsenter -t 1 -m -- "$KSUD" module install "$META_ZIP" 2>&1)
            _mi_rc=$?
        else
            _mi_out=$("$KSUD" module install "$META_ZIP" 2>&1)
            _mi_rc=$?
        fi
        printf '%s\n' "$_mi_out" >> "$LOG_FILE" 2>/dev/null
        if [ "$_mi_rc" != "0" ]; then
            echo "error=install_failed"
            exit 1
        fi
        if [ -f "$METAMODULE_DIR/metamount.sh" ]; then
            echo "ok"
        else
            echo "installed_pending"
        fi
        ;;
    meta-remount)
        _acquire_or_busy
        [ -f "$METAMODULE_DIR/metamount.sh" ] || { echo "error=no_metamodule"; exit 1; }
        if ! metamodule_mounted; then
            run_metamount_ns || true
        fi
        for _md in "$MODULES_DIR"/*; do
            [ -d "$_md" ] || continue
            _mid=${_md##*/}
            [ "$_mid" = "$MODULE_ID" ] && continue
            [ -f "$_md/disable" ] && continue
            [ -f "$_md/remove" ] && continue
            [ -f "$_md/skip_mount" ] && continue
            if [ -d "$METAMODULE_DIR/mnt/$_mid" ] || module_has_partition_dirs "$_md"; then
                sync_meta_content "$_mid" "$_md" >/dev/null 2>&1 || true
            fi
        done
        if run_metamount_ns; then
            echo "ok"
        else
            echo "error=remount_failed"
            exit 1
        fi
        ;;
    set-lsp-targets)
        _sl_raw=$(_b64_tag "${2:-}")
        mkdir -p "$HELPER_DIR" 2>/dev/null
        _sl_tmp="$LSP_TARGETS_FILE.tmp.$$"
        : > "$_sl_tmp"
        printf '%s\n' "$_sl_raw" | tr ',; \t' '\n\n\n\n' | while IFS= read -r _sl_pkg; do
            _sl_pkg=${_sl_pkg%$'\r'}
            [ -n "$_sl_pkg" ] || continue
            case "$_sl_pkg" in *[!A-Za-z0-9._]*) continue ;; esac
            printf '%s\n' "$_sl_pkg" >> "$_sl_tmp"
        done
        mv -f "$_sl_tmp" "$LSP_TARGETS_FILE" 2>/dev/null
        echo "ok"
        ;;
    clear-snapshots)
        _acquire_or_busy
        _starget=${2:-all}
        _sdel=0
        _sfreed=0
        _slist=""
        if [ "$_starget" = "all" ]; then
            for _sm in "$SNAP_ROOT"/*; do [ -d "$_sm" ] && _slist="$_slist $_sm"; done
        else
            valid_id "$_starget" || { echo "error=bad_id"; exit 1; }
            [ -d "$SNAP_ROOT/$_starget" ] && _slist="$SNAP_ROOT/$_starget"
        fi
        for _sm in $_slist; do
            for _ss in "$_sm"/*; do
                [ -d "$_ss" ] || continue
                [ -f "$_ss/locked" ] && continue
                _skz=$(snapshot_meta_field "$_ss" size_kb)
                case "$_skz" in ''|*[!0-9]*) _skz=0 ;; esac
                _sfreed=$((_sfreed + _skz))
                rm -rf "$_ss" 2>/dev/null && _sdel=$((_sdel + 1))
            done
            rmdir "$_sm" 2>/dev/null || true
        done
        echo "deleted=$_sdel"
        echo "freed_kb=$_sfreed"
        ;;
    clear-all-snapshots)
        _acquire_or_busy
        # 清空全部快照记录（包括已加锁的），用于“回到干净状态”
        _cad=0
        for _casd in "$SNAP_ROOT"/*; do
            [ -d "$_casd" ] || continue
            for _cas in "$_casd"/*; do
                [ -d "$_cas" ] || continue
                rm -rf "$_cas" 2>/dev/null && _cad=$((_cad + 1))
            done
            rmdir "$_casd" 2>/dev/null || true
        done
        rm -rf "$SNAP_ROOT"/* 2>/dev/null
        echo "deleted=$_cad"
        ;;

    # ===== 导入导出 =====
    export)
        export_snapshots "${2:-all}"
        ;;
    export-snap)
        export_snapshot "${2:-}" "${3:-}"
        ;;
    import-begin)
        mkdir -p "$EXPORT_DIR" 2>/dev/null
        rm -f "$EXPORT_DIR/import.tmp" 2>/dev/null
        : > "$EXPORT_DIR/import.tmp"
        echo "ok"
        ;;
    import-chunk)
        _ichunk=${2:-}
        # 单参数超过 ~120KB 会触发内核 MAX_ARG_STRLEN 限制，直接拒绝
        if [ "${#_ichunk}" -gt 120000 ]; then
            echo "error=chunk_too_large"
            exit 1
        fi
        mkdir -p "$EXPORT_DIR" 2>/dev/null
        if printf '%s' "$_ichunk" | "$BB" base64 -d >> "$EXPORT_DIR/import.tmp" 2>/dev/null; then
            echo "ok"
        else
            echo "error=decode"
            exit 1
        fi
        ;;
    import-finish)
        _acquire_or_busy
        import_archive "$EXPORT_DIR/import.tmp" > "$HELPER_DIR/.import_result.$$" 2>/dev/null
        _irc=$?
        cat "$HELPER_DIR/.import_result.$$" 2>/dev/null
        rm -f "$HELPER_DIR/.import_result.$$" "$EXPORT_DIR/import.tmp" 2>/dev/null
        exit $_irc
        ;;

    # ===== 错误日志 =====
    errors)
        for _ef in $(ls -1t "$ERROR_DIR" 2>/dev/null); do
            [ -f "$ERROR_DIR/$_ef" ] || continue
            _esz=$(wc -c < "$ERROR_DIR/$_ef" 2>/dev/null)
            _emt=$("$BB" stat -c %Y "$ERROR_DIR/$_ef" 2>/dev/null)
            echo "error|$_ef|$_emt|$_esz"
        done
        ;;
    error-view)
        _ef=${2:-}
        case "$_ef" in
            ''|*/*|*..*|.*) echo "error=bad_file"; exit 1 ;;
        esac
        [ -f "$ERROR_DIR/$_ef" ] || { echo "error=missing"; exit 1; }
        cat "$ERROR_DIR/$_ef" 2>/dev/null
        ;;
    error-clear)
        rm -f "$ERROR_DIR"/* 2>/dev/null
        echo "ok"
        ;;

    *)
        echo "unknown command"
        exit 1
        ;;
esac
