#!/system/bin/sh
# 卸载时停止后台任务并清理辅助文件与快照
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"

if [ -f "$PID_FILE" ]; then
    _pid=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$_pid" ] && kill "$_pid" 2>/dev/null
fi
for _lk in "$LOCK_DIR/pid" "$RELOAD_LOCK/pid" "$HELPER_DIR/update.lock/pid"; do
    [ -f "$_lk" ] || continue
    _p=$(cat "$_lk" 2>/dev/null)
    [ -n "$_p" ] && kill "$_p" 2>/dev/null
done
rm -f "$PID_FILE" 2>/dev/null
rm -rf "$HELPER_DIR" 2>/dev/null
