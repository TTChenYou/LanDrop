# 近傳 LanDrop

[简体中文](README.md) · **繁體中文** · [日本語](README.ja.md) · [English](README.en.md) · [한국어](README.ko.md)

不經過雲端的區域網路互傳應用程式。圖片、檔案和文字在 Windows、Android 和 iOS 之間直接傳輸；沒有安裝應用程式的手機掃碼開啟網頁也能收發。

| 日間 | 夜間 |
|---|---|
| ![電腦端日間模式](docs/images/zh-Hant-desktop.png) | ![手機端夜間模式](docs/images/zh-Hant-phone.png) |

## 功能

- 一次傳送多張圖片、任意檔案（單一檔案最大 4 GB）、文字、連結和程式碼
- 自動尋找同一區域網路中的裝置，用四位數配對碼完成首次認證
- 手機用系統相機掃描電腦上的 QR 碼，在瀏覽器裡雙向傳遞文字和檔案
- Android 手機開啟這個網頁時，可以直接從電腦下載並安裝 LanDrop 用戶端，不需要網際網路
- 简体中文、繁體中文、日本語、English、한국어 五種介面語言，應用程式和網頁都可隨時切換
- 日間和夜間模式，可跟隨系統或手動選擇
- 傳輸面板顯示進度、速度和剩餘時間，可取消，失敗的檔案可一鍵重試
- 收件匣依裝置和傳送批次分組，多張圖片以相簿網格顯示
- Windows：把檔案或資料夾拖進視窗傳送、縮小到系統匣、變更接收資料夾、開啟所在資料夾

## 下載

在 [Releases](https://github.com/TTChenYou/LanDrop/releases/latest) 頁面下載最新版：

- Windows：`LanDrop-Portable-<版本>.exe`，單一檔案，按兩下即可執行。也可以下載 `LanDrop-Windows-x64-<版本>.zip`，解壓縮後執行 `lan_drop.exe`。
- Android：`LanDrop-Android-<版本>.apk`，需要 Android 7.0 或以上版本。檔名帶有 `test-signed` 的是測試簽章版。

## 使用方法

### 兩台裝了 LanDrop 的裝置

1. 讓兩台裝置連線到同一個 Wi‑Fi 或區域網路，避開訪客網路和開啟了用戶端隔離的熱點。
2. 兩端開啟 LanDrop，手機端保持在前景。
3. 在「裝置」頁選擇對方，輸入對方螢幕上的四位數配對碼。此後本機可以傳送給對方。
4. 需要反向傳送時，在對方裝置上輸入本機的配對碼。
5. 在「傳送」頁選擇圖片、檔案或輸入文字。Windows 上也可以把檔案拖進視窗，再選擇裝置。

清單裡沒有出現對方時，在對方的「設定」頁查看 IP，然後點選「輸入 IP」。預設連接埠 `40442` 可以省略，也支援 `192.168.1.25:40442` 這樣的格式。

### 手機不安裝應用程式

1. 在電腦的「裝置」頁點選「顯示 QR 碼」。電腦有多個 IP 時，選擇與手機同網段的位址。
2. 用手機的系統相機掃碼並開啟網頁，配對會自動完成。
3. 網頁可以傳送文字、照片和檔案到電腦；電腦在 QR 碼視窗中點選「分享文字」或「分享檔案」，網頁會自動顯示。

手機斷網或鎖定螢幕後，網頁會自動恢復連線。點選「更新 QR 碼」會讓現有網頁全部登出。

### 從網頁安裝 Android 用戶端

Android 手機開啟上面的網頁後，頁面頂端會出現「安裝 Android 用戶端」，點選「下載 APK」即可。安裝檔由電腦直接提供，配對過期後仍然可以下載。

- 瀏覽器提醒此類檔案可能有風險時，選擇保留；系統詢問時，允許該瀏覽器安裝應用程式。
- LINE、微信等應用程式內建的瀏覽器通常不能下載安裝檔，請從選單選擇「在瀏覽器開啟」。
- 只有電腦端程式旁邊帶有 `LanDrop-Android.apk` 時才會顯示這個入口。便攜版已經包含它，用 `flutter run` 偵錯時沒有。
- 手機上的 Android 用戶端顯示 QR 碼時，也會把自己的安裝檔提供給其他 Android 手機。

### 語言與外觀

在「設定 → 外觀與語言」中選擇主題和語言，預設跟隨系統。網頁的語言選單和日夜切換按鈕在右上角，選擇會保存在手機瀏覽器中。

### Windows 的接收資料夾與系統匣

檔案預設儲存在「下載\LanDrop Inbox」，可在「設定」中變更。點選關閉按鈕時可以選擇縮小到系統匣繼續接收，或結束程式；勾選「記住我的選擇」後不再詢問。手機收到的檔案儲存在應用程式的文件目錄，可從收件匣開啟；在 iPhone 上也能從「檔案」App 的 LanDrop 目錄存取。

## 建置

需要 Flutter 3.35 或更高版本。`android`、`ios`、`windows` 三個平台專案都在儲存庫中，複製後執行 `flutter pub get` 即可，介面文字的程式碼會同時產生。

| 平台 | 需求 |
|---|---|
| Windows | Visual Studio 2022 或更高版本的「使用 C++ 的桌面開發」和 C++ ATL 元件 |
| Android | Android SDK，裝置最低 Android 7.0 |
| iOS | macOS、Xcode 和 Apple 開發者簽章，Windows 上無法建置 |

### 一次建置全部發佈檔案

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_release.ps1
```

指令碼依序建置 APK、Windows 程式和便攜版，輸出到 `build\releases`：

- `LanDrop-Portable-<版本>.exe`：單一檔案便攜版，按兩下即可執行，內含供手機下載的 APK。首次啟動會解壓縮到 `%LOCALAPPDATA%\LanDrop`。
- `LanDrop-Android-<版本>.apk`：同一個 APK，也可以自行分發。沒有正式簽章時檔名帶 `-test-signed`。

只需要 Windows 版時，先執行 `flutter build windows --release`，再執行 `scripts\build_portable_exe.ps1 -WithoutAndroid`，此時網頁不顯示 APK 下載入口。

便攜版支援參數 `--start-hidden`，適合放進開機啟動，直接在系統匣中執行。

### 簽章

- **Android**：把 `android/key.properties.example` 複製為 `android/key.properties` 並填寫自己的金鑰。沒有這個檔案時使用本機的偵錯金鑰，只適合測試；以後換成正式金鑰，已安裝的手機需要先解除安裝舊版。
- **Windows**：沒有程式碼簽章時，其他電腦可能顯示 SmartScreen 提示。取得憑證後使用 `scripts\build_signed_windows.ps1`。

詳細步驟見 [docs/SIGNING.md](docs/SIGNING.md)（英文）。

### iOS

在 macOS 上執行 `flutter pub get`，開啟 `ios/Runner.xcworkspace`，選擇自己的 Team 和 Bundle Identifier 後執行。首次使用時需要允許「區域網路」和照片權限。

### Windows 防火牆

首次啟動時請只勾選「私人網路」。如果曾經拒絕，在「Windows 安全性 → 防火牆與網路保護 → 允許應用程式通過防火牆」中放行。應用程式使用 TCP `40442`（被佔用時依序為 `40444`、`40445`、`40446`）和 UDP `40443`。

## 網路與安全

本應用程式適用於可信任的家庭或辦公室網路。**HTTP 傳輸沒有加密**，同一網路中能夠擷取封包的人可能看到內容，請不要在公共 Wi‑Fi 上傳輸敏感資料。

- **尋找裝置**：Bonjour/DNS‑SD `_landrop._tcp`、UDP 廣播，以及對已知位址的主動探測。公告中不包含配對碼和權杖。
- **配對**：配對碼驗證通過後產生 256 位元隨機權杖，接收方只儲存其 SHA‑256 摘要。權杖由 Android Keystore、iOS Keychain 或 Windows Credential Manager 保護。
- **防止暴力破解**：同一來源每分鐘最多嘗試六次，連續輸錯十次後暫停配對十分鐘，更換配對碼可立即恢復。
- **身分確認**：每批傳送前，雙方用配對權杖做一次 HMAC 互驗，再傳送權杖和內容。0.5 及更早版本沒有這一步，與它們互傳時會使用舊流程。
- **網頁**：QR 碼帶有隨機高強度金鑰，位於 URL fragment 中，不會出現在 HTTP 要求位址裡。除頁面本身和 APK 外，所有介面都要求網頁工作階段的權杖，並拒絕其他網站發起的要求。
- **檔案**：檔名會去除路徑和 Windows 保留名稱；接收中的資料寫入暫存檔，完整收到後才改為正式檔名，不會覆寫同名檔案。

介面說明見 [docs/PROTOCOL.md](docs/PROTOCOL.md)（簡體中文）。

## 開發

```text
lib/
  src/controller/       應用程式狀態與業務流程
  src/desktop/          Windows 系統匣、視窗與檔案拖放
  src/l10n/             五種語言的介面文字（ARB 檔案）
  src/models/           裝置、配對、傳輸工作和傳輸記錄
  src/screens/          各個頁面，適應電腦和手機寬度
  src/services/         尋找裝置、傳送佇列、HTTP 用戶端與伺服器、儲存、設定
  src/theme/            日間和夜間的顏色與字型
  src/widgets/          共用元件與傳輸面板
assets/web/             手機瀏覽器開啟的網頁，文字在 messages.js
windows/runner/         Windows 原生視窗：單一執行個體、拖放、標題列顏色
scripts/                建置、簽章和圖示指令碼
test/                   傳輸、配對、網頁、翻譯和介面排版測試
```

修改介面文字：編輯 `lib/src/l10n/app_*.arb`，再執行 `flutter gen-l10n`。網頁的文字在 `assets/web/messages.js`。測試會檢查每種語言的項目和預留位置是否完整。

```powershell
flutter analyze
flutter test
```

建議至少用一台實機和一台 Windows 電腦驗證，模擬器的虛擬網路經常收不到區域網路廣播。

作者：ttchenyou（ttchenyou@gmail.com）
