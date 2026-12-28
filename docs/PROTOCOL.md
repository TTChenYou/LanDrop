# LanDrop 局域网协议 v1

本文档描述当前 MVP 的内部协议，便于调试和后续实现其他客户端。协议只应暴露在可信局域网，不应直接映射到公网。

## 端口

| 用途 | 协议 | 端口 |
|---|---|---:|
| 自动发现 | Bonjour / DNS‑SD | 系统 mDNS |
| 自动发现回退 | UDP 广播 | 40443 |
| 配对与传输 | HTTP/TCP | 40442，被占用时依次为 40444、40445、40446 |

所有 JSON 均使用 UTF‑8。协议签名为 `LANDROP/1`。

## 发现

应用通过平台原生 Bonjour/DNS‑SD 注册并浏览 `_landrop._tcp` 服务，SRV 端口为实际监听端口，通常是 `40442`，TXT 记录如下：

| Key | 内容 |
|---|---|
| `signature` | `LANDROP/1` |
| `id` | 稳定的随机设备 ID |
| `name` | 用户可修改的设备名 |
| `platform` | `windows`、`android` 或 `ios` |

发现端优先使用系统解析出的 IPv4 地址，否则使用 mDNS 主机名。四位 code 不进入 DNS‑SD 记录。iOS 客户端必须在 `NSBonjourServices` 中声明 `_landrop._tcp`。

应用还会每三秒向 `255.255.255.255:40443` 发送 UTF‑8 JSON：

```json
{
  "signature": "LANDROP/1",
  "kind": "probe",
  "id": "...",
  "name": "Windows PC",
  "platform": "windows",
  "port": 40442
}
```

接收方以数据报来源 IPv4 作为设备地址。`kind` 可为 `probe` 或 `announce`；收到 `probe` 后立即回复一次 announcement。广播会从每个局域网网卡分别发出，避免只到达虚拟网卡。已配对或手动输入的地址还会定期访问 `/v1/info`，因此 Bonjour/广播任一不可用时设备仍可恢复在线。

所有发现数据都没有认证，只能用于显示和寻址。发送内容前必须先做下文的“身份确认”。

## 设备信息

`GET /v1/info` 无需认证，用于手动 IP 连接：

```json
{
  "signature": "LANDROP/1",
  "id": "...",
  "name": "...",
  "platform": "android",
  "port": 40442
}
```

## 配对

`POST /v1/pair`

```json
{
  "id": "请求方设备 ID",
  "name": "请求方设备名",
  "platform": "windows",
  "port": 40442,
  "code": "1234"
}
```

code 必须等于接收方当前屏幕显示值。成功返回：

```json
{
  "token": "256 位随机 bearer token",
  "id": "接收方设备 ID",
  "name": "接收方设备名",
  "platform": "android",
  "verify": true
}
```

`verify` 表示接收方支持“身份确认”，0.5 及更早版本没有该字段。

同一来源每分钟最多尝试六次，超出返回 `too_many_attempts`。连续十次输错后返回 `pairing_locked`，十分钟后或用户生成新 code 后恢复。

这个 token 只授权“请求方 → 接收方”的方向。双向传输需要另一端以相反方向再执行一次配对。接收方保存 token 的 SHA‑256 摘要；请求方保存原 token。

## 已认证请求

文字、文件和 ping 请求必须带：

```http
Authorization: Bearer <token>
X-Device-Id: <请求方设备 ID>
```

服务端按设备 ID 找到该方向的 token 摘要，并使用常量时间比较验证。

### 身份确认

`POST /v1/verify`，每批发送前调用一次。它只带 `X-Device-Id`，不带 bearer token，因此不会把 token 交给冒名的设备。

```json
{
  "nonce": "至少 16 个字符的随机值",
  "address": "请求方正在连接的 IPv4 地址",
  "proof": "<客户端证明>",
  "bytes": 123456
}
```

双方都知道 `SHA-256(token)` 的十六进制小写文本，以它的 UTF‑8 字节作为 HMAC‑SHA‑256 的密钥，对以下以 `\n` 连接的消息计算证明，结果写成十六进制：

```text
landrop-verify-v1
<client 或 server>
<nonce>
<address>
```

接收方依次检查：客户端证明正确，否则返回 `unauthorized`；`address` 确实是本机地址，否则返回 `address_mismatch`；磁盘能容纳可选的 `bytes`，否则返回 `insufficient_storage`。成功返回：

```json
{"ok": true, "proof": "<服务端证明>"}
```

请求方必须核对服务端证明，不正确就停止发送。`address` 参与计算，所以冒名设备无法把请求原样转给真正的设备来骗取证明。

旧版本对该路径返回 404。只有从未通过身份确认的配对才允许退回 `GET /v1/ping`；曾经支持的设备突然返回 404 时，按冒名设备处理。

### 文字

`POST /v1/text`

```json
{"text": "要传输的内容"}
```

最多 200,000 个 Dart UTF‑16 code unit。成功返回 `{"ok":true,"id":"..."}`。

### 文件

`POST /v1/file`

请求体是原始文件字节，不采用 multipart，以便稳定地流式传输大文件。

```http
Content-Length: 12345
Content-Type: image/jpeg
X-File-Name-B64: <UTF-8 文件名的 base64url>
X-Transfer-Batch-Id: <一次多选操作共用的随机 ID>
```

`X-Transfer-Batch-Id` 是可选兼容字段。发送端对一次文件/相册多选生成一个随机 ID，并在该批每个文件请求中重复使用；接收端据此把多张图片显示为同一相册批次。旧客户端未提供该字段时，界面会尝试把同设备、同方向、两分钟内连续到达的图片归为一批。

当前上限 4 GB。接收端对文件名取最后一个路径片段，替换非法字符、处理 Windows 保留名，并在重名时追加 `(2)`、`(3)`。数据先写入 `.landrop-<随机值>.part`，只有完整接收到 `Content-Length` 后才改为正式文件名并加入历史；中断、取消或超时都会删除临时文件。

连续 45 秒没有任何进展的传输视为断线。接收方可以主动取消，此时返回 `cancelled_by_receiver` 或直接断开连接。

## 局域网页面

`GET /` 返回内置的移动端页面。页面本身可以匿名加载，但所有数据接口都需要浏览器会话 token。

二维码采用以下形式，配对密钥位于 fragment 中，因此浏览器首次请求页面时不会把密钥发送到服务端：

```text
http://192.168.1.10:40442/#pair=<随机配对密钥>
```

页面 JavaScript 读取 fragment 后调用：

```http
POST /web/api/pair
Content-Type: application/json

{"key":"...","id":"浏览器随机 ID","name":"iPhone · Safari"}
```

成功响应包含独立的 bearer token。后续请求同时携带：

```http
Authorization: Bearer <浏览器 token>
X-Web-Client-Id: <浏览器随机 ID>
```

网页接口：

| 方法与路径 | 用途 |
|---|---|
| `GET /web/api/info` | 获取电脑名称 |
| `GET /web/api/items` | 获取电脑共享给网页的文字和文件元数据 |
| `POST /web/api/text` | 浏览器发送 JSON 文字到电脑 |
| `POST /web/api/upload` | 浏览器上传原始文件流，文件名使用 `X-File-Name-B64`，同一次多选共用 `X-Transfer-Batch-Id` |
| `GET /web/api/file/<id>` | 下载电脑共享的文件（保留给旧页面） |
| `POST /web/api/ticket` | 用 `{"id":"共享项 ID"}` 换取 `{"url":"/web/download/<ticket>"}` |
| `GET`、`HEAD /web/download/<ticket>` | 由浏览器直接下载，支持单段 `Range` 断点续传 |

浏览器的下载管理器无法附加 `Authorization`，所以先用会话换取随机的下载票据。票据一小时内有效，只对应一个文件，更新二维码后失效。

### 安卓客户端

以下两个接口不需要会话，因此配对过期后仍可安装：

| 方法与路径 | 用途 |
|---|---|
| `GET /web/api/android` | 返回 `{"url":"/web/LanDrop.apk","version":"0.7.0","size":36800000}`；没有可提供的安装包时返回 `{}` |
| `GET`、`HEAD /web/LanDrop.apk` | 下载安装包，支持单段 `Range` 断点续传；没有时返回 404 `file_not_found` |

Windows 提供程序目录中的 `LanDrop-Android.apk`，安卓客户端提供自身的安装包（从应用商店拆分安装时除外）。页面只在安卓浏览器中显示下载入口。

### 页面文件

页面由 `/web/style.css`、`/web/messages.js`（五种语言的文字）、`/web/page.js`（语言与日夜模式）、`/web/app.js` 和 `/web/logo.svg` 组成。带有 `Origin` 的请求必须来自本页面自身，否则返回 `foreign_origin`；`/v1/*` 拒绝一切带 `Origin` 的请求。

网页上传允许浏览器使用 chunked body，但服务端仍逐块计数并执行 4 GB 上限。网页共享列表和浏览器会话只保存在电脑进程内存中，重启应用后失效。

## 错误

错误响应为 JSON：

```json
{"error": "invalid_code"}
```

常见代码如下。

| 代码 | 含义 |
|---|---|
| `invalid_code` | 配对 code 错误 |
| `too_many_attempts` | 同一来源尝试过于频繁 |
| `pairing_locked` | 连续输错次数过多，配对已暂停 |
| `invalid_qr` | 二维码密钥已失效 |
| `unauthorized` | 未配对、配对已解除或会话失效 |
| `address_mismatch` | 身份确认中的地址不是本机地址 |
| `foreign_origin` | 请求来自其他网站 |
| `invalid_file_size` | 文件大小缺失或超过上限 |
| `incomplete_file` | 没有收到完整文件 |
| `cancelled_by_receiver` | 接收方取消了传输 |
| `insufficient_storage` | 接收方磁盘空间不足 |
| `storage_unavailable` | 接收目录无法写入 |
| `file_not_found` | 共享的文件已不存在或已停止共享 |
| `invalid_range` | 下载范围无效 |
| `request_timeout` | 请求正文接收超时 |
| `body_too_large` | JSON 正文过大 |

## 后续兼容升级

不兼容升级应改用新的签名和 URL 前缀，例如 `LANDROP/2` 与 `/v2/*`。建议 v2 增加：

- 每台设备生成的长期密钥对与证书指纹确认
- TLS 1.3 或应用层认证加密
- 文件 SHA‑256 与设备间的断点续传
- 接收前确认
