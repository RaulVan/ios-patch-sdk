#!/usr/bin/env bash
# =============================================================================
# ios_patch_sdk — 修改 IPA 二进制 SDK / MinOS 版本
# 仅修改版本信息，不处理签名（签名由外部脚本负责）
# 适用于：macOS，需要 Xcode Command Line Tools
# 用法：ios_patch_sdk <input.ipa> [output.ipa]
# =============================================================================

set -euo pipefail

# ── 颜色输出 ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}[INFO]${RESET}  $*"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
die()     { echo -e "${RED}[ERROR]${RESET} $*" >&2; exit 1; }
header()  { echo -e "\n${BOLD}── $* ──${RESET}"; }

# ── 帮助信息 ──────────────────────────────────────────────────────────────────
usage() {
    cat <<EOF
${BOLD}用法:${RESET}
  ios_patch_sdk <input.ipa> [output.ipa]

${BOLD}说明:${RESET}
  SDK / Xcode 元数据自动读取本机 Xcode iPhoneOS SDK
  最低 OS 版本保持原值
  输出 IPA 路径默认: <原名>_patched.ipa

${BOLD}示例:${RESET}
  ios_patch_sdk MyApp.ipa
  ios_patch_sdk MyApp.ipa MyApp_patched.ipa
EOF
    exit 0
}

# ── 参数解析 ──────────────────────────────────────────────────────────────────
[[ $# -eq 0 ]] && usage
[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && usage
[[ $# -gt 2 ]] && die "参数过多，使用 -h 查看帮助"
INPUT_IPA="$1"
OUTPUT_IPA="${2:-}"

# ── 环境检查 ──────────────────────────────────────────────────────────────────
header "环境检查"

for tool in xcrun xcodebuild vtool lipo unzip zip /usr/libexec/PlistBuddy; do
    command -v "$tool" &>/dev/null \
        && success "找到 $tool" \
        || die "缺少工具: $tool，请安装 Xcode Command Line Tools: xcode-select --install"
done

[[ -f "$INPUT_IPA" ]] || die "输入文件不存在: $INPUT_IPA"

DETECTED_SDK="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || true)"
DETECTED_SDK_BUILD="$(xcrun --sdk iphoneos --show-sdk-build-version 2>/dev/null || true)"
XCODE_VERSION="$(xcodebuild -version 2>/dev/null | awk '/^Xcode / {print $2; exit}')"
XCODE_BUILD="$(xcodebuild -version 2>/dev/null | awk '/^Build version / {print $3; exit}')"
[[ -n "$DETECTED_SDK" ]] || die "无法读取本机 iPhoneOS SDK 版本"
[[ -n "$DETECTED_SDK_BUILD" ]] || die "无法读取本机 iPhoneOS SDK Build"
[[ -n "$XCODE_VERSION" ]] || die "无法读取本机 Xcode 版本"
[[ -n "$XCODE_BUILD" ]] || die "无法读取本机 Xcode Build"
TARGET_SDK="$DETECTED_SDK"
[[ "$TARGET_SDK" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "SDK 版本格式错误: $TARGET_SDK"
if [[ "${TARGET_SDK%%.*}" -lt 26 ]]; then
    warn "App Store Connect 当前要求 iOS 26 SDK 或更高版本，当前本机 SDK: iphoneos${TARGET_SDK}"
fi

to_dtxcode() {
    local version="$1"
    local major minor patch
    IFS='.' read -r major minor patch <<< "$version"
    minor="${minor:-0}"
    patch="${patch:-0}"
    printf "%d%d%d" "$major" "$minor" "$patch"
}

DTSDK_BUILD="$DETECTED_SDK_BUILD"
DTPLATFORM_BUILD="$DTSDK_BUILD"
DTXCODE="$(to_dtxcode "$XCODE_VERSION")"
DTXCODE_BUILD="$XCODE_BUILD"

# ── 路径设置 ──────────────────────────────────────────────────────────────────
INPUT_ABS="$(cd "$(dirname "$INPUT_IPA")" && pwd)/$(basename "$INPUT_IPA")"
INPUT_DIR="$(dirname "$INPUT_ABS")"
INPUT_BASE="$(basename "$INPUT_IPA" .ipa)"

[[ -z "$OUTPUT_IPA" ]] && OUTPUT_IPA="${INPUT_DIR}/${INPUT_BASE}_patched.ipa"
mkdir -p "$(dirname "$OUTPUT_IPA")"
OUTPUT_ABS="$(cd "$(dirname "$OUTPUT_IPA")" && pwd)/$(basename "$OUTPUT_IPA")"

WORK_DIR="$(mktemp -d /tmp/patch_ipa_XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

info "输入:       $INPUT_ABS"
info "输出:       $OUTPUT_ABS"
info "目标 SDK:   iphoneos${TARGET_SDK}"
info "Xcode:      ${XCODE_VERSION:-未知} (${DTXCODE_BUILD})"
info "SDK Build:  $DTSDK_BUILD"

# ── 解包 ──────────────────────────────────────────────────────────────────────
header "解包 IPA"

EXTRACT_DIR="$WORK_DIR/extracted"
mkdir -p "$EXTRACT_DIR"
unzip -q "$INPUT_ABS" -d "$EXTRACT_DIR" || die "解压失败，请确认是有效的 IPA 文件"

PAYLOAD_DIR="$EXTRACT_DIR/Payload"
[[ -d "$PAYLOAD_DIR" ]] || die "IPA 内未找到 Payload 目录"

APP_PATH="$(find "$PAYLOAD_DIR" -name "*.app" -maxdepth 1 | head -1)"
[[ -n "$APP_PATH" ]] || die "Payload 内未找到 .app"

APP_NAME="$(basename "$APP_PATH" .app)"
BINARY_PATH="$APP_PATH/$APP_NAME"
PLIST_PATH="$APP_PATH/Info.plist"

[[ -f "$BINARY_PATH" ]] || die "主二进制不存在: $BINARY_PATH"
[[ -f "$PLIST_PATH"  ]] || die "Info.plist 不存在: $PLIST_PATH"

success "App:    $APP_NAME"
success "Binary: $BINARY_PATH"

# ── 打印当前版本信息 ──────────────────────────────────────────────────────────
header "当前版本信息"

info "Mach-O Build Version:"
vtool -show-build "$BINARY_PATH" 2>/dev/null || warn "vtool 读取失败（可能是 FAT binary）"

OLD_MINOS="$(/usr/libexec/PlistBuddy -c "Print :MinimumOSVersion" "$PLIST_PATH" 2>/dev/null || echo "未知")"
OLD_SDK="$(/usr/libexec/PlistBuddy   -c "Print :DTSDKName"         "$PLIST_PATH" 2>/dev/null || echo "未知")"
[[ "$OLD_MINOS" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "Info.plist MinimumOSVersion 格式错误: $OLD_MINOS"
info "Info.plist MinimumOSVersion: $OLD_MINOS"
info "Info.plist DTSDKName:        $OLD_SDK"
info "最低 OS 版本:                保持原值"

# ── vtool 修改函数（支持 FAT binary）─────────────────────────────────────────
macho_platform_version() {
    vtool -show-build "$1" 2>/dev/null | awk '/minos / {print $2; exit} /version / {print $2; exit}'
}

macho_uses_version_min() {
    vtool -show-build "$1" 2>/dev/null | grep -q "LC_VERSION_MIN_IPHONEOS"
}

patch_macho_slice() {
    local src="$1"
    local dst="$2"
    local src_minos

    src_minos="$(macho_platform_version "$src")"
    [[ "$src_minos" =~ ^[0-9]+(\.[0-9]+)?$ ]] || src_minos="$OLD_MINOS"

    if macho_uses_version_min "$src"; then
        vtool -set-version-min ios "$src_minos" "$TARGET_SDK" \
              -replace -output "$dst" "$src" 2>/dev/null \
        || vtool -set-build-version ios "$src_minos" "$TARGET_SDK" \
                 -replace -output "$dst" "$src" 2>/dev/null
    else
        vtool -set-build-version ios "$src_minos" "$TARGET_SDK" \
              -replace -output "$dst" "$src" 2>/dev/null \
        || vtool -set-version-min ios "$src_minos" "$TARGET_SDK" \
                 -replace -output "$dst" "$src" 2>/dev/null
    fi
}

patch_macho() {
    local src="$1"
    local tmp="${src}.patched_$$"

    if lipo -info "$src" 2>/dev/null | grep -q "Non-fat"; then
        # 单架构
        patch_macho_slice "$src" "$tmp" \
        || { warn "  vtool 无法处理: $(basename "$src")，跳过"; return 0; }
    else
        # FAT binary：逐架构修改后重新合并
        local archs
        archs=$(lipo -info "$src" 2>/dev/null | sed 's/.*are: //' | tr ' ' '\n' | grep -v '^$')
        local slices=()

        for arch in $archs; do
            local slice_src="$WORK_DIR/slice_${arch}_$(basename "$src")_src"
            local slice_dst="$WORK_DIR/slice_${arch}_$(basename "$src")_dst"
            lipo "$src" -thin "$arch" -output "$slice_src"
            patch_macho_slice "$slice_src" "$slice_dst" \
            || { warn "  架构 $arch 修改失败，使用原始 slice"; cp "$slice_src" "$slice_dst"; }
            slices+=("$slice_dst")
        done

        lipo -create "${slices[@]}" -output "$tmp"
    fi

    cp "$tmp" "$src"
    rm -f "$tmp"
}

# ── 修改主二进制 ──────────────────────────────────────────────────────────────
header "修改主二进制 Mach-O"

info "修改: $APP_NAME"
patch_macho "$BINARY_PATH"
success "主二进制修改完成"

info "修改后 Build Version:"
vtool -show-build "$BINARY_PATH" 2>/dev/null || true

# ── 修改嵌入 Frameworks ───────────────────────────────────────────────────────
header "修改嵌入 Frameworks"

if [[ -d "$APP_PATH/Frameworks" ]]; then
    while IFS= read -r -d '' fw_binary; do
        fw_name="$(basename "$(dirname "$fw_binary")" .framework)"
        [[ "$(basename "$fw_binary")" == "$fw_name" ]] || continue
        info "修改 Framework: $fw_name"
        patch_macho "$fw_binary"
        success "完成: $fw_name"
    done < <(find "$APP_PATH/Frameworks" -type f -perm +111 -print0 2>/dev/null)
else
    info "无嵌入 Frameworks，跳过"
fi

# ── 修改 App Extensions ───────────────────────────────────────────────────────
header "修改 App Extensions"

if [[ -d "$APP_PATH/PlugIns" ]]; then
    while IFS= read -r -d '' ext_app; do
        ext_name="$(basename "$ext_app" .appex)"
        ext_binary="$ext_app/$ext_name"
        if [[ -f "$ext_binary" ]]; then
            info "修改 Extension: $ext_name"
            patch_macho "$ext_binary"
            success "完成: $ext_name"
        fi
        # 同步 Extension 的 Info.plist
        ext_plist="$ext_app/Info.plist"
        if [[ -f "$ext_plist" ]]; then
            /usr/libexec/PlistBuddy -c "Set :DTSDKName iphoneos${TARGET_SDK}" "$ext_plist" 2>/dev/null || true
            /usr/libexec/PlistBuddy -c "Set :DTPlatformVersion $TARGET_SDK" "$ext_plist" 2>/dev/null || true
            /usr/libexec/PlistBuddy -c "Set :DTSDKBuild $DTSDK_BUILD" "$ext_plist" 2>/dev/null || true
            /usr/libexec/PlistBuddy -c "Set :DTPlatformBuild $DTPLATFORM_BUILD" "$ext_plist" 2>/dev/null || true
            /usr/libexec/PlistBuddy -c "Set :DTXcode $DTXCODE" "$ext_plist" 2>/dev/null || true
            /usr/libexec/PlistBuddy -c "Set :DTXcodeBuild $DTXCODE_BUILD" "$ext_plist" 2>/dev/null || true
        fi
    done < <(find "$APP_PATH/PlugIns" -name "*.appex" -maxdepth 1 -print0 2>/dev/null)
else
    info "无 App Extensions，跳过"
fi

# ── 修改 Info.plist ───────────────────────────────────────────────────────────
header "修改 Info.plist"

PB="/usr/libexec/PlistBuddy"

plist_set_file() {
    local plist="$1" key="$2" val="$3"
    if $PB -c "Print :${key}" "$plist" &>/dev/null; then
        $PB -c "Set :${key} ${val}" "$plist"
    else
        $PB -c "Add :${key} string ${val}" "$plist"
    fi
}

plist_set() {
    local key="$1" val="$2"
    plist_set_file "$PLIST_PATH" "$key" "$val"
    success "  $key = $val"
}

plist_set "DTSDKName"         "iphoneos${TARGET_SDK}"
plist_set "DTPlatformVersion" "$TARGET_SDK"
plist_set "DTSDKBuild"        "$DTSDK_BUILD"
plist_set "DTPlatformBuild"   "$DTPLATFORM_BUILD"
plist_set "DTXcode"           "$DTXCODE"
plist_set "DTXcodeBuild"      "$DTXCODE_BUILD"

if [[ -d "$APP_PATH/Frameworks" ]]; then
    while IFS= read -r -d '' fw_plist; do
        plist_set_file "$fw_plist" "DTSDKName" "iphoneos${TARGET_SDK}" 2>/dev/null || true
        plist_set_file "$fw_plist" "DTPlatformVersion" "$TARGET_SDK" 2>/dev/null || true
        plist_set_file "$fw_plist" "DTSDKBuild" "$DTSDK_BUILD" 2>/dev/null || true
        plist_set_file "$fw_plist" "DTPlatformBuild" "$DTPLATFORM_BUILD" 2>/dev/null || true
        plist_set_file "$fw_plist" "DTXcode" "$DTXCODE" 2>/dev/null || true
        plist_set_file "$fw_plist" "DTXcodeBuild" "$DTXCODE_BUILD" 2>/dev/null || true
    done < <(find "$APP_PATH/Frameworks" -name Info.plist -print0 2>/dev/null)
fi

# ── 重新打包 ──────────────────────────────────────────────────────────────────
header "重新打包 IPA"

info "打包 → $OUTPUT_ABS"
rm -f "$OUTPUT_ABS"
(cd "$EXTRACT_DIR" && zip -qr "$OUTPUT_ABS" Payload)
success "打包完成"

# ── 摘要 ──────────────────────────────────────────────────────────────────────
header "完成"

OUTPUT_SIZE=$(du -sh "$OUTPUT_ABS" | awk '{print $1}')
echo -e "
${BOLD}修改摘要:${RESET}
  输入 IPA:          $(basename "$INPUT_ABS")
  输出 IPA:          $OUTPUT_ABS  (${OUTPUT_SIZE})
  MinimumOSVersion:  $OLD_MINOS  （保持原值）
  DTSDKName:         $OLD_SDK  →  iphoneos${TARGET_SDK}
  Mach-O SDK:        已通过 vtool 修改

${YELLOW}下一步:${RESET}
  使用你的重签名脚本对输出 IPA 进行签名后提交
"
