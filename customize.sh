#!/system/bin/sh
# 安装脚本（KernelSU 会 source 本文件）
ui_print "- 设置模块文件权限"

set_perm_recursive "$MODPATH" 0 0 0755 0644
for _f in action.sh service.sh hotinstall.sh uninstall.sh customize.sh webui.sh; do
    [ -f "$MODPATH/$_f" ] && set_perm "$MODPATH/$_f" 0 0 0755
done
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
[ -d "$MODPATH/webroot" ] && set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644

# 较新的 KernelSU 支持安装时热应用：装完不用重启就能启动守护进程
if [ "$KSU_HAS_HOT_INSTALL" = "true" ]; then
    export MODULE_HOT_INSTALL_REQUEST=true
    export MODULE_HOT_RUN_SCRIPT=hotinstall.sh
    ui_print "- 当前 KernelSU 支持热安装，安装完成后立即生效"
else
    ui_print "- 当前 KernelSU 不支持热安装：重启一次，或在模块页点「操作」启动守护进程"
fi

ui_print "- 安装完成：之后新装的模块会在约 2～4 秒内自动生效，无需重启"
ui_print "- 可在模块 WebUI 里查看状态、安装热重载元模块、配置 LSPosed 目标应用与自动重启 Zygote"
