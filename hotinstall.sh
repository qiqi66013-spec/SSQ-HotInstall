#!/system/bin/sh
# 新版 KernelSU 自带热安装完成后执行的脚本：立刻启动守护进程
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"
say "=== SSQ热安装已热安装，正在启动守护进程 ==="
"$BB" sh "$MODDIR/bin/start_daemon.sh"
