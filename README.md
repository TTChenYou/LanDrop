# 近传 LanDrop

一个不经过云端的局域网互传应用。同一套 Flutter 代码运行在 Android、iOS 和 Windows，支持双向发送：

- 手机相册中的多张图片（一次多选作为同一批次发送）
- 任意文件（单个最大 4 GB）
- 文字、链接和代码片段
- 接收历史、图片缩略图、复制文字和打开文件
- 电脑显示二维码，iPhone/Android 用系统相机打开局域网页面
- 网页与电脑双向共享文字和文件，iPhone 无需安装 IPA
- 收件箱按设备和发送批次分组，多图以相册网格显示
- 传输面板显示真实进度、速度和剩余时间，可随时取消，失败的文件可一键重试
- Windows 可把文件直接拖进窗口发送，接收目录可在“设置”中更改
- Windows 关闭窗口时可选择最小化到右下角系统托盘或退出程序，并可记住选择；重复打开程序会唤起已运行的窗口
- Windows 收件批次和文件提供“打开所在文件夹”按钮
- 两台 Windows 电脑之间也可发现、配对并双向发送多文件和文字
- 全平台使用统一 LanDrop 品牌图标，作者信息为 ttchenyou

设备优先通过系统原生 Bonjour/DNS‑SD 自动发现，同时使用 UDP 广播和已配对地址主动探测作为回退；服务发现被访客 Wi‑Fi 或路由器拦截时，也可以输入对方 IP。首次连接采用双方各自屏幕上的四位 code：你输入对方 code 后获得“向对方发送”的权限，对方也输入你的 code 后完成双向认证。

## 当前状态

这是一个可运行的 MVP 源码工程。业务代码、协议、网页端、界面、Android/iOS 权限覆盖文件和测试均已包含。

要求：

- Flutter 3.35 或更高版本
- Android：Android SDK，最低 Android 7.0（API 24）
- Windows：Visual Studio 2022 的“使用 C++ 的桌面开发”，并安装 C++ ATL 组件
- iOS：macOS、Xcode 和 Apple 开发者签名环境（Windows 无法编译 iOS）

Flutter 官方支持由同一个项目编译原生 Windows、Android 和 iOS 应用，桌面支持说明见 [Flutter Desktop 文档](https://docs.flutter.dev/platform-integration/desktop)。

## 第一次生成平台工程

在 Windows PowerShell 中：

```powershell
.\scripts\bootstrap.ps1
```

脚本会在安全的临时目录运行 `flutter create`，只把缺少的 `android`、`ios`、`windows` 平台目录复制回来，然后应用本项目的局域网与相册权限配置。现有平台目录不会被覆盖。

在 macOS/Linux 中：

```bash
chmod +x scripts/bootstrap.sh
./scripts/bootstrap.sh
```

如果升级 Flutter 后需要重建某个平台，请先自行备份并移走对应平台目录，再执行脚本。

## 运行与构建

### Windows

调试运行：

```powershell
flutter run -d windows
```

完整检查并构建 Release：

```powershell
.\scripts\build_windows.ps1
```

输出目录为 `build\windows\x64\runner\Release`。首次启动监听局域网端口时，Windows 防火墙会询问权限，请只勾选“专用网络”。如未弹出或曾拒绝，需要在“Windows 安全中心 → 防火墙 → 允许应用”中放行本应用的专用网络访问；自动发现会使用 TCP `40442` 和 UDP `40443`。如果 `40442` 被其他程序占用，应用会依次改用 `40444`、`40445`、`40446`，实际端口显示在“设置”页。

生成便于分发的单文件 EXE：

```powershell
flutter build windows --release
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_portable_exe.ps1
```

输出为 `build\releases\LanDrop-Portable-0.6.0.exe`，对方只需复制并双击这一个文件。Flutter Windows 应用运行时仍包含多个 DLL；便携启动器把它们压缩在 EXE 内，首次启动自动解压到 `%LOCALAPPDATA%\LanDrop\app-0.6.0`，后续直接复用，因此兼顾“一个文件分发”和正常启动速度。该 EXE 当前没有代码签名，其他电脑可能显示 Windows SmartScreen 提示；正式对外分发需要受信任的代码签名证书。

如需添加到 Windows 开机启动并直接进入托盘，可让快捷方式使用参数 `LanDrop-Portable-0.6.0.exe --start-hidden`。

取得受信任的 PFX 代码签名证书后，可使用：

```powershell
$password = Read-Host "PFX password" -AsSecureString
.\scripts\build_signed_windows.ps1 `
  -PfxPath C:\secure\ttchenyou-code-signing.pfx `
  -PfxPassword $password
```

脚本会依次签署内部程序和便携 EXE，并添加 SHA‑256 时间戳和验证签名。完整说明见 [docs/SIGNING.md](docs/SIGNING.md)。

### Android

连接手机或启动模拟器后：

```powershell
flutter run -d android
flutter build apk --release
```

Release APK 位于 `build\app\outputs\flutter-apk\app-release.apk`。复制 `android/key.properties.example` 为私有的 `android/key.properties` 并填写上传密钥后，Gradle 会自动使用正式签名；未配置时只会生成测试用的 debug 签名包。

### iOS

把项目复制到 macOS，执行：

```bash
flutter pub get
open ios/Runner.xcworkspace
```

在 Xcode 中选择自己的 Team 和唯一 Bundle Identifier，再连接 iPhone 运行。首次发现设备时，iOS 会弹出“本地网络”权限；从相册发送时会请求照片权限，两项都需要允许。上架 App Store 前还需要设置正式图标、签名、隐私说明和商店资料。

## 使用方法

1. 让两台设备连接同一个 Wi‑Fi，避免访客网络或开启了客户端隔离的热点。
2. 两端打开 LanDrop，并保持在前台。
3. 在设备列表选择对方，输入对方页面显示的四位 code。
4. 此时本机可以向对方发送。要实现反向发送，在对方设备上输入本机 code。
5. 进入“发送”页点击“从相册多选”，一次选中的照片会作为同一批发送；也可以选择其他文件或粘贴文字。Windows 上还可以把文件拖进窗口，再选择要发送的设备。发送和接收过程显示在底部的传输面板，可以单独取消或重试。
6. 收件箱先按来源设备分组，再按每次发送批次分组；同一批多图显示为相册网格，超过六张可进入完整图库。
7. Windows 接收文件默认保存在“下载/LanDrop Inbox”，可在“设置”中更改；批次标题或单个文件右侧的文件夹按钮可直接打开所在目录。手机接收文件保存在应用 Documents 下，可从应用收件箱打开。iOS 已开启文件共享，因此也能在“文件”App 的 LanDrop 目录中访问。

### 两台 Windows 电脑互传

支持。两台电脑都运行 LanDrop 并连接同一局域网后，会像手机与电脑一样显示为在线设备。双方各输入一次对方的四位 code 即可完成双向认证，之后可发送多文件或文字。若路由器阻止自动发现，可在另一台电脑的“设置”页查看 IP，再用“输入 IP”连接。

在 Windows 点击窗口右上角关闭按钮时，应用会询问：

- “最小化到托盘”：隐藏窗口但继续接收资料；点击右下角 LanDrop 图标可恢复。Windows 可能把新图标放入右下角 `^` 折叠菜单。
- “退出程序”：停止局域网服务并退出。
- “取消”：保持当前窗口。

勾选“记住我的选择”后不再询问，可在“设置”中改回。如果退出时仍有文件在传输，应用始终会先提醒。

托盘图标右键菜单也可以显示窗口或退出程序。

如果托盘图标创建失败，应用会保留主窗口和任务栏入口，不会把窗口隐藏到无法找回的状态。

自动发现失败时，在对方“设置”页查看 IP，然后点击“输入 IP”。默认端口为 `40442`，也支持 `192.168.1.25:40442` 格式。

### iPhone 不安装 App 的用法

1. 在 Windows 版“设备”页点击“显示二维码”。
2. 电脑有多个 IP 时，优先选择与 iPhone Wi‑Fi 同网段的地址。
3. iPhone 使用系统“相机”扫描二维码并打开 Safari。
4. 页面自动使用二维码中的一次性高强度密钥完成网页配对。
5. 手机网页可以向电脑发送文字、照片和文件；电脑在二维码窗口中选择“共享文字”或“共享文件”，手机网页会自动刷新并提供复制或下载。

手机暂时断网或锁屏后，网页会自动恢复连接，只有会话被撤销时才需要重新扫码。

二维码密钥位于 URL fragment 中，不会包含在首次 HTTP 请求地址里。点击“更新二维码”会撤销现有网页会话。网页传输只在电脑应用运行期间可用，电脑 IP 改变后需要重新显示并扫描二维码。

## 网络协议与安全边界

- 自动发现：注册 Bonjour/DNS‑SD `_landrop._tcp` 服务，并在 UDP `40443` 周期广播同一份公开设备信息；已知设备还会通过 `/v1/info` 主动探测。以上方式都不公布四位 code 或认证令牌。
- TCP `40442`：内置 HTTP 服务，提供设备信息、配对、文字和文件流接口。
- 配对：code 验证通过后生成 256 位随机令牌；接收方只持久化令牌的 SHA‑256 摘要。令牌数据由 Android Keystore、iOS Keychain 或 Windows Credential Manager 保护。
- 网页配对：二维码携带随机高强度配对密钥；验证后签发独立浏览器 bearer token。所有网页上传、下载和轮询接口都要求该 token。
- 防爆破：同一来源每分钟最多尝试六次 code；连续输错十次后暂停配对十分钟，点击刷新生成新 code 可立即恢复。
- 身份确认：自动发现的公告没有认证，任何设备都能冒用别人的 ID。因此每批发送前，双方先用配对令牌做一次 HMAC 互验，确认对方确实是已配对设备，再发送令牌和内容。0.5 及更早版本没有这一步，和它们互传时会退回旧流程。
- 来源检查：拒绝其他网站通过浏览器向本机接口发起的请求。
- 文件：文件名会去除路径和 Windows 特殊/保留名称，避免目录穿越；收发都采用带背压的流式处理，不把整个文件读进内存。接收中的数据写入隐藏的 `.landrop-*.part` 临时文件，完整收到后才改为正式文件名，不会留下看似完整的半个文件，也不会覆盖同名文件。
- 解除配对：立即删除本机保存和接受的令牌，之后需重新输入 code。

本 MVP 面向可信家庭/办公局域网。HTTP 传输本身**没有端到端加密**，同一网络中具备抓包或中间人能力的攻击者仍可能看到内容或令牌。不要在公共 Wi‑Fi 传敏感资料。生产级版本建议升级为基于设备证书的 TLS、配对时展示证书指纹，并增加接收确认和可选文件哈希校验。

详细接口说明见 [docs/PROTOCOL.md](docs/PROTOCOL.md)。

## 项目结构

```text
lib/
  src/controller/       应用状态与业务编排
  src/desktop/          Windows 托盘、窗口与文件拖放
  src/models/           设备、配对、传输任务和传输记录
  src/services/         设备发现、发送队列、HTTP 客户端、存储与设置
  src/services/server/  HTTP 服务的配对防护、文件接收、网页会话与下载
  src/screens/          响应式 Windows/手机界面，每个页面一个文件
  src/widgets/          共用组件与传输面板
assets/web/             扫码后在手机浏览器中打开的网页
windows/runner/         Windows 原生窗口：单实例、拖放、静默启动
platform_overrides/     Android 与 iOS 权限配置
scripts/                平台生成和 Windows 构建脚本
test/                   传输、配对、网页端、发现与存储测试
```

品牌源图位于 `assets/brand/landrop_icon_source.png`。安装 Pillow 后可运行 `python scripts/generate_icons.py`，统一重建 Windows ICO、托盘 ICO、Android mipmap 和 iOS AppIcon。

作者：ttchenyou

邮箱：ttchenyou@gmail.com

## 检查

```powershell
flutter pub get
flutter analyze
flutter test
```

建议至少用一台真机和一台 Windows 电脑验证；Android/iOS 模拟器的虚拟网络经常无法接收局域网广播，不能代表真机行为。
