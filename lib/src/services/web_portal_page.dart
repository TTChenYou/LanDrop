const webPortalPage = r'''<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
  <meta name="color-scheme" content="light dark">
  <title>近传 LanDrop</title>
  <style>
    :root { color-scheme: light dark; --blue:#2563eb; --bg:#f4f7fb; --card:#fff;
      --text:#152033; --muted:#64748b; --line:#dbe3ef; --ok:#15803d; --bad:#b91c1c; }
    @media (prefers-color-scheme:dark) { :root { --bg:#0f172a; --card:#172033;
      --text:#eef3fb; --muted:#a9b6ca; --line:#334155; } }
    * { box-sizing:border-box; } body { margin:0; background:var(--bg); color:var(--text);
      font:16px/1.5 system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif; }
    main { width:min(760px,100%); margin:auto; padding:24px 16px 64px; }
    header { display:flex; gap:12px; align-items:center; margin-bottom:22px; }
    .logo { width:46px;height:46px;border-radius:15px;background:var(--blue);color:white;
      display:grid;place-items:center;font-size:25px;font-weight:800; }
    h1,h2,p { margin:0; } h1 { font-size:24px; } h2 { font-size:19px;margin-bottom:12px; }
    .muted { color:var(--muted);font-size:14px; }
    .card { background:var(--card);border:1px solid var(--line);border-radius:18px;
      padding:18px;margin-top:14px;box-shadow:0 8px 30px rgba(15,23,42,.05); }
    textarea { width:100%;min-height:120px;resize:vertical;border:1px solid var(--line);
      border-radius:12px;padding:12px;font:inherit;background:transparent;color:inherit; }
    input[type=file] { width:100%;padding:13px;border:1px dashed var(--line);border-radius:12px; }
    button { border:0;border-radius:12px;padding:11px 16px;font:inherit;font-weight:650;
      background:var(--blue);color:#fff;cursor:pointer; }
    button.secondary { background:transparent;color:var(--blue);border:1px solid var(--blue); }
    button:disabled { opacity:.5;cursor:default; } .actions { display:flex;gap:10px;
      justify-content:flex-end;margin-top:12px;flex-wrap:wrap; }
    #status { padding:11px 14px;border-radius:12px;background:rgba(37,99,235,.1);
      color:var(--blue);margin-bottom:12px; }
    #status.ok { color:var(--ok);background:rgba(21,128,61,.1); }
    #status.bad { color:var(--bad);background:rgba(185,28,28,.1); }
    .item { border-top:1px solid var(--line);padding:13px 0;display:flex;gap:12px;
      align-items:flex-start;justify-content:space-between; }
    .item:first-of-type { border-top:0; } .item-text { white-space:pre-wrap;
      overflow-wrap:anywhere;max-height:180px;overflow:auto; }
    .pill { display:inline-block;padding:3px 9px;border-radius:99px;background:rgba(37,99,235,.1);
      color:var(--blue);font-size:12px;margin-bottom:5px; }
    .hidden { display:none!important; }
  </style>
</head>
<body>
<main>
  <header><div class="logo">⇄</div><div><h1>近传 LanDrop</h1>
    <p class="muted" id="computerName">局域网网页传输</p></div></header>
  <div id="status">正在与电脑配对…</div>
  <section id="workspace" class="hidden">
    <div class="card"><h2>发送文字到电脑</h2>
      <textarea id="text" maxlength="200000" placeholder="输入或粘贴文字、链接、代码…"></textarea>
      <div class="actions"><button id="sendText">发送文字</button></div>
    </div>
    <div class="card"><h2>发送图片或文件到电脑</h2>
      <input id="files" type="file" multiple>
      <p class="muted" style="margin-top:8px">文件仅在当前局域网中传输。</p>
      <div class="actions"><button id="sendFiles">发送所选文件</button></div>
    </div>
    <div class="card"><h2>电脑共享给我的资料</h2>
      <div id="items"><p class="muted">电脑还没有共享资料。</p></div>
    </div>
  </section>
</main>
<script>
(function () {
  "use strict";
  var tokenKey = "landrop.web.token.v1";
  var idKey = "landrop.web.id.v1";
  var token = localStorage.getItem(tokenKey) || "";
  var statusBox = document.getElementById("status");
  var workspace = document.getElementById("workspace");

  function setStatus(message, kind) {
    statusBox.textContent = message;
    statusBox.className = kind || "";
  }
  function clientId() {
    var value = localStorage.getItem(idKey);
    if (!value) {
      value = "web-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2);
      localStorage.setItem(idKey, value);
    }
    return value;
  }
  function authHeaders(extra) {
    var headers = extra || {};
    headers.Authorization = "Bearer " + token;
    headers["X-Web-Client-Id"] = clientId();
    return headers;
  }
  async function jsonResponse(response) {
    var body = {};
    try { body = await response.json(); } catch (_) {}
    if (!response.ok) throw new Error(body.error || ("HTTP " + response.status));
    return body;
  }
  async function pairIfNeeded() {
    var pairKey = new URLSearchParams(location.hash.slice(1)).get("pair");
    if (pairKey) {
      var response = await fetch("/web/api/pair", {
        method:"POST", headers:{"Content-Type":"application/json"},
        body:JSON.stringify({key:pairKey,id:clientId(),name:browserName()})
      });
      var data = await jsonResponse(response);
      token = data.token;
      localStorage.setItem(tokenKey, token);
      history.replaceState(null, "", location.pathname);
    }
    if (!token) throw new Error("请重新扫描电脑上的二维码");
    await loadInfo();
    await loadItems();
    workspace.classList.remove("hidden");
    setStatus("已安全配对，可以开始传输", "ok");
  }
  function browserName() {
    var ua = navigator.userAgent;
    if (/iPhone|iPad/.test(ua)) return "iPhone / iPad 浏览器";
    if (/Android/.test(ua)) return "Android 浏览器";
    return "网页浏览器";
  }
  async function loadInfo() {
    var response = await fetch("/web/api/info", {headers:authHeaders()});
    var data = await jsonResponse(response);
    document.getElementById("computerName").textContent = "已连接 " + data.name;
  }
  async function loadItems() {
    var response = await fetch("/web/api/items", {headers:authHeaders()});
    var data = await jsonResponse(response);
    renderItems(data.items || []);
  }
  function renderItems(items) {
    var root = document.getElementById("items");
    root.replaceChildren();
    if (!items.length) {
      var empty = document.createElement("p"); empty.className = "muted";
      empty.textContent = "电脑还没有共享资料。"; root.appendChild(empty); return;
    }
    items.forEach(function (item) {
      var row = document.createElement("div"); row.className = "item";
      var content = document.createElement("div"); content.style.minWidth = "0";
      var pill = document.createElement("span"); pill.className = "pill";
      pill.textContent = item.kind === "file" ? "文件" : "文字";
      content.appendChild(pill);
      var value = document.createElement("div"); value.className = "item-text";
      value.textContent = item.kind === "file" ? item.fileName : item.text;
      content.appendChild(value); row.appendChild(content);
      var button = document.createElement("button"); button.className = "secondary";
      button.textContent = item.kind === "file" ? "下载" : "复制";
      button.onclick = function () {
        if (item.kind === "file") downloadFile(item.id, item.fileName);
        else copyText(item.text || "");
      };
      row.appendChild(button); root.appendChild(row);
    });
  }
  async function copyText(value) {
    try { await navigator.clipboard.writeText(value); setStatus("文字已复制", "ok"); }
    catch (_) {
      var input = document.createElement("textarea"); input.value = value;
      document.body.appendChild(input); input.select(); document.execCommand("copy");
      input.remove(); setStatus("文字已复制", "ok");
    }
  }
  async function downloadFile(id, name) {
    try {
      setStatus("正在下载 " + name + "…");
      var response = await fetch("/web/api/file/" + encodeURIComponent(id),
        {headers:authHeaders()});
      if (!response.ok) await jsonResponse(response);
      var blob = await response.blob();
      var link = document.createElement("a"); link.href = URL.createObjectURL(blob);
      link.download = name; document.body.appendChild(link); link.click(); link.remove();
      setTimeout(function () { URL.revokeObjectURL(link.href); }, 1000);
      setStatus("文件已下载", "ok");
    } catch (error) { setStatus("下载失败：" + error.message, "bad"); }
  }
  function encodeName(value) {
    var bytes = new TextEncoder().encode(value), binary = "";
    bytes.forEach(function (byte) { binary += String.fromCharCode(byte); });
    return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }
  document.getElementById("sendText").onclick = async function () {
    var text = document.getElementById("text").value.trim();
    if (!text) { setStatus("请先输入文字", "bad"); return; }
    try {
      this.disabled = true; setStatus("正在发送文字…");
      await jsonResponse(await fetch("/web/api/text", {
        method:"POST", headers:authHeaders({"Content-Type":"application/json"}),
        body:JSON.stringify({text:text})
      }));
      document.getElementById("text").value = "";
      setStatus("文字已发送到电脑", "ok");
    } catch (error) { setStatus("发送失败：" + error.message, "bad"); }
    finally { this.disabled = false; }
  };
  document.getElementById("sendFiles").onclick = async function () {
    var files = Array.from(document.getElementById("files").files || []);
    if (!files.length) { setStatus("请先选择文件", "bad"); return; }
    try {
      this.disabled = true;
      var batchId = clientId() + "-" + Date.now().toString(36) + "-" +
        Math.random().toString(36).slice(2);
      for (var i = 0; i < files.length; i++) {
        var file = files[i]; setStatus("正在发送 " + file.name + "（" + (i + 1) + "/" + files.length + "）");
        await jsonResponse(await fetch("/web/api/upload", {
          method:"POST",
          headers:authHeaders({"Content-Type":file.type || "application/octet-stream",
            "X-File-Name-B64":encodeName(file.name),
            "X-Transfer-Batch-Id":batchId}),
          body:file
        }));
      }
      document.getElementById("files").value = "";
      setStatus("文件已发送到电脑", "ok");
    } catch (error) { setStatus("发送失败：" + error.message, "bad"); }
    finally { this.disabled = false; }
  };
  pairIfNeeded().catch(function (error) {
    localStorage.removeItem(tokenKey); token = "";
    setStatus("配对失败：" + error.message, "bad");
  });
  setInterval(function () { if (token) loadItems().catch(function () {}); }, 3000);
})();
</script>
</body>
</html>''';
