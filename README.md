# 近传 LanDrop

**简体中文** · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [English](README.en.md) · [한국어](README.ko.md)

不经过云端的局域网互传应用。图片、文件和文字在 Windows、Android 和 iOS 之间直接传输；没有安装应用的手机扫码打开网页也能收发。

| 日间 | 夜间 |
|---|---|
| ![电脑端日间模式](docs/images/zh-Hans-desktop.png) | ![手机端夜间模式](docs/images/zh-Hans-phone.png) |

## 功能

- 一次发送多张图片、任意文件（单个最大 4 GB）、文字、链接和代码
- 自动发现同一局域网中的设备，用四位配对码完成首次认证
- 手机用系统相机扫描电脑上的二维码，在浏览器里双向传递文字和文件
- 安卓手机打开这个网页时，可以直接从电脑下载并安装 LanDrop 客户端，不需要外网
- 简体中文、繁體中文、日本語、English、한국어 五种界面语言，应用和网页都可随时切换
- 日间和夜间模式，可跟随系统或手动选择
- 传输面板显示进度、速度和剩余时间，可取消，失败的文件可一键重试
- 收件箱按设备和发送批次分组，多图以相册网格显示
- Windows：把文件或文件夹拖进窗口发送、最小化到系统托盘、更改接收目录、打开所在文件夹

## 下载

在 [Releases](https://github.com/TTChenYou/LanDrop/releases/latest) 页面下载最新版：

- Windows：`LanDrop-Portable-<版本>.exe`，单个文件，双击即可运行。也可以下载 `LanDrop-Windows-x64-<版本>.zip`，解压后运行 `lan_drop.exe`。
- 安卓：`LanDrop-Android-<版本>.apk`，需要 Android 7.0 或更高版本。文件名带 `test-signed` 的是测试签名版。

## 使用方法

### 两台装了 LanDrop 的设备

1. 让两台设备连接同一个 Wi‑Fi 或局域网，避开访客网络和开启了客户端隔离的热点。
2. 两端打开 LanDrop，手机端保持在前台。
3. 在“设备”页选择对方，输入对方屏幕上的四位配对码。此后本机可以向对方发送。
4. 需要反向发送时，在对方设备上输入本机的配对码。
5. 在“发送”页选择图片、文件或输入文字。Windows 上也可以把文件拖进窗口，再选择设备。

列表里没有出现对方时，在对方的“设置”页查看 IP，然后点击“输入 IP”。默认端口 `40442` 可以省略，也支持 `192.168.1.25:40442` 这样的格式。

### 手机不安装应用

1. 在电脑的“设备”页点击“显示二维码”。电脑有多个 IP 时，选择与手机同网段的地址。
2. 用手机的系统相机扫码并打开网页，配对自动完成。
3. 网页可以向电脑发送文字、照片和文件；电脑在二维码窗口中点击“共享文字”或“共享文件”，网页会自动显示。

手机断网或锁屏后，网页会自动恢复连接。点击“更新二维码”会让现有网页全部退出。

### 从网页安装安卓客户端

安卓手机打开上面的网页后，页面顶部会出现“安装安卓客户端”，点击“下载 APK”即可。安装包由电脑直接提供，配对过期后仍然可以下载。

- 浏览器提醒此类文件可能有风险时，选择保留；系统询问时，允许该浏览器安装应用。
- 微信等应用内置的浏览器通常不能下载安装包，请从菜单选择“在浏览器打开”。
- 只有电脑端程序旁边带有 `LanDrop-Android.apk` 时才会显示这个入口。便携版已经包含它，用 `flutter run` 调试时没有。
- 手机上的安卓客户端显示二维码时，也会把自己的安装包提供给其他安卓手机。

### 语言与外观

在“设置 → 外观与语言”中选择主题和语言，默认跟随系统。网页的语言菜单和日夜切换按钮在右上角，选择会保存在手机浏览器中。

### Windows 的接收目录与托盘

文件默认保存在“下载\LanDrop Inbox”，可在“设置”中更改。点击关闭按钮时可以选择最小化到托盘继续接收，或退出程序；勾选“记住我的选择”后不再询问。手机收到的文件保存在应用的文档目录，可从收件箱打开；在 iPhone 上也能从“文件”App 的 LanDrop 目录访问。

## 构建

需要 Flutter 3.35 或更高版本。`android`、`ios`、`windows` 三个平台工程都在仓库中，克隆后运行 `flutter pub get` 即可，界面文字的代码会同时生成。

| 平台 | 要求 |
|---|---|
| Windows | Visual Studio 2022 或更高版本的“使用 C++ 的桌面开发”和 C++ ATL 组件 |
| Android | Android SDK，设备最低 Android 7.0 |
| iOS | macOS、Xcode 和 Apple 开发者签名，Windows 上无法构建 |

### 一次构建全部发布文件

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_release.ps1
```

脚本依次构建 APK、Windows 程序和便携版，输出到 `build\releases`：

- `LanDrop-Portable-<版本>.exe`：单文件便携版，双击即可运行，内含供手机下载的 APK。首次启动会解压到 `%LOCALAPPDATA%\LanDrop`。
- `LanDrop-Android-<版本>.apk`：同一个 APK，也可以自行分发。没有正式签名时文件名带 `-test-signed`。

只需要 Windows 版时，先运行 `flutter build windows --release`，再运行 `scripts\build_portable_exe.ps1 -WithoutAndroid`，此时网页不显示 APK 下载入口。

便携版支持参数 `--start-hidden`，适合放进开机启动，直接在托盘中运行。

### 签名

- **Android**：把 `android/key.properties.example` 复制为 `android/key.properties` 并填写自己的密钥。没有这个文件时使用本机的调试密钥，只适合测试；以后换成正式密钥，已安装的手机需要先卸载旧版。
- **Windows**：没有代码签名时，其他电脑可能显示 SmartScreen 提示。取得证书后使用 `scripts\build_signed_windows.ps1`。

详细步骤见 [docs/SIGNING.md](docs/SIGNING.md)。

### iOS

在 macOS 上运行 `flutter pub get`，打开 `ios/Runner.xcworkspace`，选择自己的 Team 和 Bundle Identifier 后运行。首次使用时需要允许“本地网络”和照片权限。

### Windows 防火墙

首次启动时请只勾选“专用网络”。如果曾经拒绝，在“Windows 安全中心 → 防火墙和网络保护 → 允许应用通过防火墙”中放行。应用使用 TCP `40442`（被占用时依次为 `40444`、`40445`、`40446`）和 UDP `40443`。

## 网络与安全

本应用面向可信的家庭或办公网络。**HTTP 传输没有加密**，同一网络中能够抓包的人可能看到内容，请不要在公共 Wi‑Fi 上传输敏感资料。

- **发现**：Bonjour/DNS‑SD `_landrop._tcp`、UDP 广播，以及对已知地址的主动探测。公告中不包含配对码和令牌。
- **配对**：配对码验证通过后生成 256 位随机令牌，接收方只保存其 SHA‑256 摘要。令牌由 Android Keystore、iOS Keychain 或 Windows Credential Manager 保护。
- **防爆破**：同一来源每分钟最多尝试六次，连续输错十次后暂停配对十分钟，更换配对码可立即恢复。
- **身份确认**：每批发送前，双方用配对令牌做一次 HMAC 互验，再发送令牌和内容。0.5 及更早版本没有这一步，与它们互传时会使用旧流程。
- **网页**：二维码携带随机高强度密钥，位于 URL fragment 中，不会出现在 HTTP 请求地址里。除页面本身和 APK 外，所有接口都要求网页会话的令牌，并拒绝其他网站发起的请求。
- **文件**：文件名去除路径和 Windows 保留名称；接收中的数据写入临时文件，完整收到后才改为正式文件名，不会覆盖同名文件。

接口说明见 [docs/PROTOCOL.md](docs/PROTOCOL.md)。

## 开发

```text
lib/
  src/controller/       应用状态与业务编排
  src/desktop/          Windows 托盘、窗口与文件拖放
  src/l10n/             五种语言的界面文字（ARB 文件）
  src/models/           设备、配对、传输任务和传输记录
  src/screens/          各个页面，适配电脑和手机宽度
  src/services/         设备发现、发送队列、HTTP 客户端与服务端、存储、设置
  src/theme/            日间和夜间的颜色与字体
  src/widgets/          共用组件与传输面板
assets/web/             手机浏览器打开的网页，文字在 messages.js
windows/runner/         Windows 原生窗口：单实例、拖放、标题栏颜色
scripts/                构建、签名和图标脚本
test/                   传输、配对、网页、翻译和界面排版测试
```

修改界面文字：编辑 `lib/src/l10n/app_*.arb`，再运行 `flutter gen-l10n`。网页的文字在 `assets/web/messages.js`。测试会检查每种语言的条目和占位符是否完整。

```powershell
flutter analyze
flutter test
```

建议至少用一台真机和一台 Windows 电脑验证，模拟器的虚拟网络经常收不到局域网广播。

作者：ttchenyou（ttchenyou@gmail.com）
