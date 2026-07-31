# LanDrop 局域网协议 v1

本文档描述当前 MVP 的内部协议，便于调试和后续实现其他客户端。协议只应暴露在可信局域网，不应直接映射到公网。

## 端口

| 用途 | 协议 | 端口 |
|---|---|---:|
| 自动发现 | Bonjour / DNS‑SD | 系统 mDNS |
| 自动发现回退 | UDP 广播 | 40443 |
| 配对与传输 | HTTP/TCP | 40442 |

所有 JSON 均使用 UTF‑8。协议签名为 `LANDROP/1`。

## 发现

应用通过平台原生 Bonjour/DNS‑SD 注册并浏览 `_landrop._tcp` 服务，SRV 端口为 `40442`，TXT 记录如下：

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

接收方以数据报来源 IPv4 作为设备地址。`kind` 可为 `probe` 或 `announce`；收到 `probe` 后立即回复一次 announcement。已配对或手动输入的地址还会定期访问 `/v1/info`，因此 Bonjour/广播任一不可用时设备仍可恢复在线。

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
  "platform": "android"
}
```

这个 token 只授权“请求方 → 接收方”的方向。双向传输需要另一端以相反方向再执行一次配对。接收方保存 token 的 SHA‑256 摘要；请求方保存原 token。

## 已认证请求

文字、文件和 ping 请求必须带：

```http
Authorization: Bearer <token>
X-Device-Id: <请求方设备 ID>
```

服务端按设备 ID 找到该方向的 token 摘要，并使用常量时间比较验证。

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

当前上限 4 GB。接收端对文件名取最后一个路径片段，替换非法字符、处理 Windows 保留名，并在重名时追加 `(2)`、`(3)`。只有完整接收到 `Content-Length` 后才加入历史。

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

{"key":"...","id":"浏览器随机 ID","name":"iPhone / iPad 浏览器"}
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
| `GET /web/api/file/<id>` | 下载电脑共享的文件 |

网页上传允许浏览器使用 chunked body，但服务端仍逐块计数并执行 4 GB 上限。网页共享列表和浏览器会话只保存在电脑进程内存中，重启应用后失效。

## 错误

错误响应为 JSON：

```json
{"error": "invalid_code"}
```

常见代码：

- `invalid_code`
- `too_many_attempts`
- `unauthorized`
- `invalid_file_size`
- `incomplete_file`
- `body_too_large`

## 后续兼容升级

不兼容升级应改用新的签名和 URL 前缀，例如 `LANDROP/2` 与 `/v2/*`。建议 v2 增加：

- 每台设备生成的长期密钥对与证书指纹确认
- TLS 1.3 或应用层认证加密
- 文件 SHA‑256 与断点续传
- 接收前确认、设备能力协商和取消传输
