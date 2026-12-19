#!/system/bin/sh
# 启动（或重启）热安装守护进程。由 service.sh / hotinstall.sh 调用。
BASE=${0%/*}
. "$BASE/common.sh"

# 先停掉旧的守护进程
if [ -f "$PID_FILE" ]; then
    _old=$(cat "$PID_FILE" 2>/dev/null)
    if [ -n "$_old" ] && kill -0 "$_old" 2>/dev/null; then
        kill "$_old" 2>/dev/null
        sleep 0.3
    fi
    rm -f "$PID_FILE" 2>/dev/null
fi
# 不要在这里清 LOCK_DIR：那可能是 hot_apply 正在使用的锁；残留锁由 hot_apply 自己判断清理。

# 在后台启动；daemon.sh 自己写 PID 文件
("$BB" setsid "$BB" sh "$MODULE_DIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &)
sleep 0.4

if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE" 2>/dev/null)" 2>/dev/null; then
    say "守护进程运行中（PID $(cat "$PID_FILE")）"
else
    say "! 守护进程启动失败，可查看 $LOG_FILE"
fi
