ui_print "************************************************"
ui_print " SDM845 Android 17 SurfaceView 硬解裁剪修复 v1.0"
ui_print "************************************************"

ORIG64="109b18577c3e69e71f6cb158c9b54bfbae38622595751c48515332b9bd913dd9"
PATCH64="ea5df5dc926c5be9bfe77778a621e4e02f67a2b558cf4c3cfc234d850c4e7073"
ORIG32="ba8b7a5899942104b8e5f2a1ec889c362cd4d5cbfe0af55a2c348daff21a8177"
PATCH32="d916b93384f876eead74b8b88f88763c0fbacfdbe6b377ab8ed9232797f88998"

REAL_LIB64="/system/lib64/libgui.so"
if [ -f "/data/adb/ksu/bin/busybox" ]; then
  BB="/data/adb/ksu/bin/busybox"
elif command -v sha256sum >/dev/null 2>&1; then
  BB=""
fi

calc_sha256() {
  if [ -n "$BB" ]; then
    "$BB" sha256sum "$1" | "$BB" awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

CUR64=$(calc_sha256 "$REAL_LIB64" 2>/dev/null)
ui_print "- 当前 /system/lib64/libgui.so SHA256:"
ui_print "  $CUR64"

if [ "$CUR64" != "$ORIG64" ] && [ "$CUR64" != "$PATCH64" ]; then
  abort "! 检测到系统 libgui.so 版本已变更，为防止卡开机已中止安装（需按新 ROM 重新提取补丁）"
fi

if [ -f "/system/lib/libgui.so" ]; then
  CUR32=$(calc_sha256 "/system/lib/libgui.so" 2>/dev/null)
  if [ "$CUR32" != "$ORIG32" ] && [ "$CUR32" != "$PATCH32" ]; then
    abort "! 检测到 32位 libgui.so 版本已变更，已安全中止安装"
  fi
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm_recursive "$MODPATH/system/lib64" 0 0 0755 0644 u:object_r:system_lib_file:s0
if [ -d "$MODPATH/system/lib" ]; then
  set_perm_recursive "$MODPATH/system/lib" 0 0 0755 0644 u:object_r:system_lib_file:s0
fi

ui_print "- 已完成 libgui.so (64位 + 32位) slotExpansion=0 补丁部署"
ui_print "- 重启手机后全机所有 SurfaceView 硬解应用即可恢复正常全屏！"
