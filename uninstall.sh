#!/system/bin/sh
# 卸载时停止守护进程并清理辅助文件
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"

if [ -f "$PID_FILE" ]; then
    _pid=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$_pid" ] && kill "$_pid" 2>/dev/null
fi
rm -f "$PID_FILE" 2>/dev/null
rm -rf "$LOCK_DIR" 2>/dev/null
