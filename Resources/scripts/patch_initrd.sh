#!/bin/bash
# ============================================================
# 用途：检测 / 给 BlueStacks Air 的引导镜像 initrd_hvf.img 注入 Magisk（Kitsune Mask）
# 调用时机：由 App「打补丁」步骤调用（也可在终端手动执行）
#
# 用法：
#   patch_initrd.sh check     只检测当前镜像是否已打过补丁
#   patch_initrd.sh patch     打补丁（含备份、注入、自校验、写回）
#
# 环境变量（App 会传）：
#   BS_APP      BlueStacks.app 路径        默认 /Applications/BlueStacks.app
#   PAYLOAD     magisk 素材目录            必填（含 magisk.apk、magisk.rc）
#   BACKUP_DIR  原版镜像备份目录           必填（patch 模式）
#
# 输出约定（供 App 解析）：
#   OK:<消息>   成功信息
#   ERR:<消息>  失败信息
#   INFO:<消息> 过程信息
# 退出码：0 成功；1 环境问题；2 校验失败（已自动回滚）
# ============================================================
set -uo pipefail

# 固定使用系统自带工具，避免被 homebrew / 第三方 PATH 里的 GNU 版 sed、cpio 改变语义
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

MODE="${1:-check}"
BS_APP="${BS_APP:-/Applications/BlueStacks.app}"
IMG="$BS_APP/Contents/img/initrd_hvf.img"

info() { echo "INFO:$*"; }
ok()   { echo "OK:$*"; }
err()  { echo "ERR:$*"; }

# ---------- 前置检查 ----------
[ -d "$BS_APP" ] || { err "找不到 BlueStacks：$BS_APP"; exit 1; }
[ -f "$IMG" ]    || { err "找不到引导镜像：$IMG"; exit 1; }

BS_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$BS_APP/Contents/Info.plist" 2>/dev/null || echo "unknown")
info "BlueStacks 版本：$BS_VER"

# 临时工作目录（TMPDIR 不含空格，避免 cpio 与路径引用的坑）
WORK=$(mktemp -d "${TMPDIR:-/tmp}/bsroot.XXXXXX") || { err "无法创建临时目录"; exit 1; }
cleanup() { rm -rf "$WORK" 2>/dev/null; }
trap cleanup EXIT

# ---------- 解包镜像到指定目录 ----------
unpack_to() {
    local img="$1" dest="$2"
    mkdir -p "$dest" || return 1
    ( cd "$dest" && cpio -idm --quiet < "$img" ) 2>/dev/null
    # cpio 解包部分文件时可能返回非 0，用关键文件是否存在来判断成败
    [ -f "$dest/boot/stage2.sh" ] || return 1
    return 0
}

# ---------- check 模式 ----------
if [ "$MODE" = "check" ]; then
    if unpack_to "$IMG" "$WORK/x"; then
        if [ -d "$WORK/x/boot/magisk" ] && [ -f "$WORK/x/boot/magisk/magisk64" ]; then
            ok "已打过补丁（存在 /boot/magisk）"
            exit 0
        fi
        ok "未打补丁（干净原版，含 stage2.sh）"
        exit 0
    fi
    err "解包失败：镜像里找不到 boot/stage2.sh，该版本可能不兼容"
    exit 1
fi

# ---------- patch 模式 ----------
[ -n "${PAYLOAD:-}" ]   || { err "缺少 PAYLOAD 环境变量"; exit 1; }
[ -n "${BACKUP_DIR:-}" ] || { err "缺少 BACKUP_DIR 环境变量"; exit 1; }
[ -f "$PAYLOAD/magisk.apk" ] || { err "缺少 $PAYLOAD/magisk.apk"; exit 1; }
[ -f "$PAYLOAD/magisk.rc" ]  || { err "缺少 $PAYLOAD/magisk.rc"; exit 1; }

info "解包当前镜像…"
unpack_to "$IMG" "$WORK/u" || { err "解包失败：找不到 boot/stage2.sh，该 BlueStacks 版本可能不兼容，已中止"; exit 1; }

# 已打过补丁则直接跳过（幂等）
if [ -d "$WORK/u/boot/magisk" ] && [ -f "$WORK/u/boot/magisk/magisk64" ]; then
    ok "当前镜像已含 Magisk，跳过打补丁"
    exit 0
fi

# 安全校验：stage2.sh 里 exec /init 必须恰好 1 处，否则说明结构异常，不敢动
CNT=$(grep -c '^[[:space:]]*exec[[:space:]]*/init[[:space:]]*$' "$WORK/u/boot/stage2.sh" 2>/dev/null || echo 0)
if [ "$CNT" -ne 1 ]; then
    err "stage2.sh 里 exec /init 出现 ${CNT} 次（预期 1 次），结构异常，已中止"
    exit 1
fi
info "stage2.sh 结构校验通过（exec /init 唯一）"

# 1) 备份原版镜像（同名不覆盖，自动加时间戳后缀）
mkdir -p "$BACKUP_DIR" || { err "无法创建备份目录：$BACKUP_DIR"; exit 1; }
BAK="$BACKUP_DIR/initrd_hvf_原版_${BS_VER}_$(date +%Y%m%d_%H%M%S).img"
cp "$IMG" "$BAK" || { err "备份失败：$BAK"; exit 1; }
if [ "$(shasum -a 256 "$IMG" | awk '{print $1}')" != "$(shasum -a 256 "$BAK" | awk '{print $1}')" ]; then
    err "备份校验不一致，已中止"
    exit 1
fi
ok "原版镜像已备份：$BAK"

# 2) 从 APK 里取 magisk 四件套（arm64）
info "从 magisk.apk 提取二进制…"
mkdir -p "$WORK/apk"
unzip -oq "$PAYLOAD/magisk.apk" \
    'lib/arm64-v8a/libmagisk64.so' \
    'lib/arm64-v8a/libmagiskinit.so' \
    'lib/arm64-v8a/libmagiskpolicy.so' \
    'assets/stub.apk' -d "$WORK/apk" 2>/dev/null
for f in libmagisk64.so libmagiskinit.so libmagiskpolicy.so; do
    [ -f "$WORK/apk/lib/arm64-v8a/$f" ] || { err "APK 里缺少 ${f}，APK 可能损坏"; exit 1; }
done
[ -f "$WORK/apk/assets/stub.apk" ] || { err "APK 里缺少 assets/stub.apk"; exit 1; }

# 3) 注入到解包目录
mkdir -p "$WORK/u/boot/magisk"
cp "$WORK/apk/lib/arm64-v8a/libmagisk64.so"     "$WORK/u/boot/magisk/magisk64"
cp "$WORK/apk/lib/arm64-v8a/libmagiskinit.so"   "$WORK/u/boot/magisk/magiskinit"
cp "$WORK/apk/lib/arm64-v8a/libmagiskpolicy.so" "$WORK/u/boot/magisk/magiskpolicy"
cp "$WORK/apk/assets/stub.apk"                  "$WORK/u/boot/magisk/stub.apk"
chmod 700 "$WORK/u/boot/magisk/"*
cp "$PAYLOAD/magisk.rc" "$WORK/u/boot/magisk.rc"
info "已注入 /boot/magisk 四件套与 magisk.rc"

# 4) 改写 stage2.sh：摘掉原 exec /init，在末尾先装 magisk.rc 再 exec /init
#    不用 sed -i（BSD/GNU/toybox 语义不同），改用 grep -v 过滤 + 覆盖
S2="$WORK/u/boot/stage2.sh"
[ -n "$(tail -c 1 "$S2")" ] && echo "" >> "$S2"
grep -v -E '^[[:space:]]*exec[[:space:]]*/init[[:space:]]*$' "$S2" > "$S2.new" || true
mv "$S2.new" "$S2"
cat >> "$S2" <<'BSTK'
log_echo "Installing magisk.rc"
cat /boot/magisk.rc >> /init.bst.rc
die_if_error "Cannot install magisk.rc"

exec /init
BSTK

# 5) 重新打包
info "重新打包镜像…"
( cd "$WORK/u" && find . | cpio -H newc -o --quiet 2>/dev/null | gzip -9 > "$WORK/patched.img" ) || {
    err "重新打包失败"; exit 1; }
[ -s "$WORK/patched.img" ] || { err "打包产物为空"; exit 1; }

# 6) 自校验：解包产物再验一遍，任何一项不过就中止（不写回）
info "校验补丁产物…"
unpack_to "$WORK/patched.img" "$WORK/v" || { err "补丁产物解包失败，已中止（原镜像未改动）"; exit 2; }
for f in magisk64 magiskinit magiskpolicy stub.apk; do
    [ -f "$WORK/v/boot/magisk/$f" ] || { err "产物缺少 /boot/magisk/${f}，已中止（原镜像未改动）"; exit 2; }
done
[ -f "$WORK/v/boot/magisk.rc" ] || { err "产物缺少 /boot/magisk.rc，已中止（原镜像未改动）"; exit 2; }
NEWCNT=$(grep -c '^exec /init$' "$WORK/v/boot/stage2.sh" 2>/dev/null || echo 0)
if [ "$NEWCNT" -ne 1 ]; then
    err "产物 stage2.sh 里 exec /init 出现 ${NEWCNT} 次（预期 1 次），已中止（原镜像未改动）"
    exit 2
fi
grep -q 'cat /boot/magisk.rc >> /init.bst.rc' "$WORK/v/boot/stage2.sh" || {
    err "产物 stage2.sh 未正确注入 magisk.rc，已中止（原镜像未改动）"; exit 2; }
ok "产物校验通过：magisk 四件套齐全、stage2.sh 注入正确、exec /init 唯一"

# 7) 写回 BlueStacks（这一步会触发 macOS「App 管理」授权弹窗）
info "写回 BlueStacks.app（若系统弹「想要修改其他 App」，请点允许）…"
if ! cp "$WORK/patched.img" "$IMG" 2>"$WORK/cperr"; then
    REASON=$(cat "$WORK/cperr" 2>/dev/null)
    err "写回失败：${REASON:-权限被拒绝}"
    err "请到 系统设置 → 隐私与安全性 → App 管理，给本 App 打勾后重试"
    exit 2
fi

# 8) 写回后核对哈希
H1=$(shasum -a 256 "$WORK/patched.img" | awk '{print $1}')
H2=$(shasum -a 256 "$IMG" | awk '{print $1}')
if [ "$H1" != "$H2" ]; then
    err "写回后哈希不一致（期望 ${H1}，实际 ${H2}），请用备份还原"
    exit 2
fi
ok "补丁已写入，哈希校验一致：$H2"
ok "打补丁完成（原版备份在 ${BAK}）"
exit 0
