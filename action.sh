#!/system/bin/sh
# KernelSU 模块页「操作」按钮：立即应用所有待生效模块；守护进程未运行时先启动它
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"

rotate_log
rescue_repair_metamodule

if ! daemon_running; then
    echo "守护进程未运行，正在启动…"
    "$BB" sh "$MODDIR/bin/start_daemon.sh"
fi
refresh_status

if [ -f "$NO_AUTO_FILE" ]; then
    echo "自动模式：已关闭（$NO_AUTO_FILE 存在）"
else
    echo "自动模式：已开启（发现新模块约 2～4 秒后自动应用（LSPosed 模块自动安装 APK 并重开目标应用））"
fi
if [ -f "$AUTO_ZYGOTE_FILE" ]; then
    echo "自动重启 Zygote：已开启"
else
    echo "自动重启 Zygote：已关闭"
fi
echo "待生效模块："
_pending=0
for _d in "$UPDATE_DIR"/*; do
    [ -d "$_d" ] || continue
    echo "  - ${_d##*/}"
    _pending=$((_pending + 1))
done
[ "$_pending" = "0" ] && echo "  （无）"

echo "待卸载模块："
_removing=0
for _d in "$MODULES_DIR"/*; do
    [ -d "$_d" ] || continue
    [ -f "$_d/remove" ] || continue
    echo "  - ${_d##*/}"
    _removing=$((_removing + 1))
done
[ "$_removing" = "0" ] && echo "  （无）"
echo ""

"$BB" sh "$MODDIR/bin/hot_apply.sh"
_rc=$?

if [ "$_pending" = "0" ] && [ "$_removing" = "0" ]; then
    echo ""
    echo "提示：先到模块管理里安装模块，不用重启，再回来点这个按钮即可。"
fi
if [ "$_removing" -gt 0 ]; then
    echo ""
    echo "卸载完成：回到模块管理页刷新一下，已卸载的模块不再显示。"
fi
echo ""
echo "最近日志（$LOG_FILE）："
tail -n 25 "$LOG_FILE" 2>/dev/null
exit "$_rc"
