#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

INSTALL_DIR="/usr/local/bin"
SCRIPT_NAME="ios_patch_sdk"
SOURCE_SCRIPT="patch_ipa_sdk.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_PATH="$SCRIPT_DIR/$SOURCE_SCRIPT"
TARGET_PATH="$INSTALL_DIR/$SCRIPT_NAME"
USE_SUDO=0

msg() {
    case "$1" in
        install_start) echo "开始安装 iOS SDK 修补工具... / Starting iOS SDK Patch Tool installation..." ;;
        create_dir) echo "创建目录 / Creating directory" ;;
        copy_script) echo "复制脚本到 / Copying script to" ;;
        set_perm) echo "设置执行权限 / Setting execution permissions" ;;
        set_owner) echo "设置所有者 / Setting owner" ;;
        verify) echo "验证安装... / Verifying installation..." ;;
        verify_success) echo "安装验证成功 / Installation verified successfully" ;;
        install_complete) echo "iOS SDK 修补工具已安装完成 / iOS SDK Patch Tool has been installed successfully" ;;
        uninstall_start) echo "卸载 iOS SDK 修补工具... / Uninstalling iOS SDK Patch Tool..." ;;
        uninstall_success) echo "卸载成功 / Uninstallation successful" ;;
        error_not_macos) echo "此脚本只能在 macOS 系统上运行 / This script can only run on macOS" ;;
        error_no_xcode) echo "未检测到 Xcode Command Line Tools / Xcode Command Line Tools not detected" ;;
        error_install_xcode) echo "请运行 xcode-select --install 安装 / Please run xcode-select --install to install" ;;
        error_no_source) echo "找不到源文件 / Source file not found" ;;
        error_need_sudo) echo "需要管理员权限来安装 / Administrator privileges required for installation" ;;
        error_enter_pass) echo "请输入密码 / Please enter your password" ;;
        error_uninstall) echo "卸载失败 / Uninstallation failed" ;;
        warning_not_found) echo "未找到已安装的脚本 / Installed script not found" ;;
        *) echo "$1" ;;
    esac
}

print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}" >&2
}

print_warning() {
    echo -e "${YELLOW}! $1${NC}"
}

check_environment() {
    if [[ "$(uname)" != "Darwin" ]]; then
        print_error "$(msg error_not_macos)"
        exit 1
    fi

    if ! xcode-select -p &>/dev/null; then
        print_warning "$(msg error_no_xcode)"
        print_warning "$(msg error_install_xcode)"
        exit 1
    fi

    for tool in xcrun xcodebuild vtool lipo unzip zip /usr/libexec/PlistBuddy; do
        if ! command -v "$tool" &>/dev/null; then
            print_error "缺少工具 / Missing tool: $tool"
            exit 1
        fi
    done

    if [[ ! -f "$SOURCE_PATH" ]]; then
        print_error "$(msg error_no_source): $SOURCE_PATH"
        exit 1
    fi
}

check_permissions() {
    if [[ -d "$INSTALL_DIR" && -w "$INSTALL_DIR" && ( ! -e "$TARGET_PATH" || -w "$TARGET_PATH" ) ]]; then
        USE_SUDO=0
        return
    fi

    USE_SUDO=1
    if ! sudo -n true 2>/dev/null; then
        print_warning "$(msg error_need_sudo)"
        print_warning "$(msg error_enter_pass)"
    fi
}

run_cmd() {
    if [[ "$USE_SUDO" -eq 1 ]]; then
        sudo "$@"
    else
        "$@"
    fi
}

install_script() {
    if [[ ! -d "$INSTALL_DIR" ]]; then
        run_cmd mkdir -p "$INSTALL_DIR"
        print_success "$(msg create_dir) $INSTALL_DIR"
    fi

    run_cmd cp "$SOURCE_PATH" "$TARGET_PATH"
    print_success "$(msg copy_script) $TARGET_PATH"

    run_cmd chmod 755 "$TARGET_PATH"
    print_success "$(msg set_perm)"

    if [[ "$USE_SUDO" -eq 1 ]]; then
        run_cmd chown root:wheel "$TARGET_PATH"
        print_success "$(msg set_owner)"
    fi
}

verify_installation() {
    echo "$(msg verify)"

    [[ -f "$TARGET_PATH" ]] || {
        print_error "$(msg verify)"
        exit 1
    }

    [[ -x "$TARGET_PATH" ]] || {
        print_error "$(msg verify)"
        exit 1
    }

    "$TARGET_PATH" -h >/dev/null
    print_success "$(msg verify_success)"
    echo
    print_success "$(msg install_complete)"
    echo "ios_patch_sdk -h"
}

cleanup() {
    if [[ $? -ne 0 ]]; then
        print_error "安装过程中发生错误，正在清理... / Error occurred during installation, cleaning up..."
        run_cmd rm -f "$TARGET_PATH" 2>/dev/null || true
    fi
}

uninstall() {
    echo "$(msg uninstall_start)"

    if [[ -f "$TARGET_PATH" ]]; then
        check_permissions
        run_cmd rm -f "$TARGET_PATH" || {
            print_error "$(msg error_uninstall)"
            exit 1
        }
        print_success "$(msg uninstall_success)"
    else
        print_warning "$(msg warning_not_found)"
    fi
}

main() {
    if [[ "${1:-}" == "--uninstall" ]]; then
        uninstall
        exit 0
    fi

    echo "$(msg install_start)"
    echo

    trap cleanup EXIT

    check_environment
    check_permissions
    install_script
    verify_installation
}

main "$@"
