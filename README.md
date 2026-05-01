# ios_patch_sdk

`ios_patch_sdk` 用于修改 IPA 内 Mach-O 与 plist 的 iPhoneOS SDK / Xcode 元数据，目标版本自动读取本机 Xcode iPhoneOS SDK，`MinimumOSVersion` 保持 IPA 原值。

## 功能

- 修改主 App Mach-O 的 `LC_BUILD_VERSION sdk`
- 修改嵌入 Framework Mach-O 的 `LC_BUILD_VERSION sdk`
- 修改主 App、Framework、Extension 的 `DTSDKName`、`DTPlatformVersion`、`DTSDKBuild`、`DTPlatformBuild`、`DTXcode`、`DTXcodeBuild`
- 输出 `<原名>_patched.ipa`
- 支持自定义输出路径

## 安装

```bash
./install.sh
```

安装脚本会把 `patch_ipa_sdk.sh` 安装为 `/usr/local/bin/ios_patch_sdk`。

安装后全局命令：

```bash
ios_patch_sdk -h
```

卸载：

```bash
./install.sh --uninstall
```

## 使用

```bash
ios_patch_sdk /path/to/input.ipa
ios_patch_sdk /path/to/input.ipa /path/to/output.ipa
```

示例：

```bash
ios_patch_sdk ~/Downloads/app.ipa
ios_patch_sdk ~/Downloads/app.ipa ~/Downloads/app_patched.ipa
```

## 验证

```bash
unzip -q app_patched.ipa -d /tmp/app_verify
/usr/libexec/PlistBuddy -c 'Print :DTSDKName' /tmp/app_verify/Payload/*.app/Info.plist
vtool -show-build /tmp/app_verify/Payload/*.app/*
```

## 注意

修改 Mach-O 后需要重新签名 IPA，再上传 App Store Connect。

## 开发

语法检查：

```bash
bash -n patch_ipa_sdk.sh
bash -n install.sh
```

安装验证：

```bash
./install.sh
command -v ios_patch_sdk
ios_patch_sdk -h
```
