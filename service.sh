#!/system/bin/sh
# KernelSU late_start 服务阶段：开机启动热安装守护进程
MODDIR=${0%/*}
HOTINSTALL_BOOT=1 sh "$MODDIR/bin/start_daemon.sh"
