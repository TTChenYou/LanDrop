(function () {
  "use strict";

  var TOKEN_KEY = "landrop.web.token.v1";
  var ID_KEY = "landrop.web.id.v1";
  var POLL_MS = 3000;
  var ERRORS = {
    unauthorized: "网页会话已失效，请重新扫描电脑上的二维码",
    invalid_qr: "二维码已经失效，请在电脑上重新打开二维码并扫描",
    too_many_attempts: "尝试次数过多，请一分钟后再试",
    invalid_file_size: "文件超过 4 GB",
    file_too_large: "文件超过 4 GB",
    insufficient_storage: "电脑存储空间不足",
    storage_unavailable: "电脑无法写入接收目录",
    file_not_found: "文件已不存在或已停止共享",
    incomplete_file: "传输中断",
    cancelled_by_receiver: "电脑端取消了接收",
    network: "连接不上电脑，请确认 LanDrop 正在运行且手机在同一 Wi‑Fi"
  };

  var token = localStorage.getItem(TOKEN_KEY) || "";
  var connected = false;
  var lastItems = "";
  var queue = [];
  var uploading = false;

  function $(id) { return document.getElementById(id); }

  function setStatus(message, kind) {
    $("status").textContent = message;
    $("status").className = kind || "";
  }

  function make(tag, className, text) {
    var element = document.createElement(tag);
    if (className) element.className = className;
    if (text !== undefined) element.textContent = text;
    return element;
  }

  function formatBytes(bytes) {
    var units = ["B", "KB", "MB", "GB"], index = 0;
    while (bytes >= 1024 && index < units.length - 1) { bytes /= 1024; index++; }
    return (index === 0 ? bytes : bytes.toFixed(1)) + " " + units[index];
  }

  function clientId() {
    var value = localStorage.getItem(ID_KEY);
    if (!value) {
      // crypto.randomUUID needs HTTPS, getRandomValues does not.
      var bytes = crypto.getRandomValues(new Uint8Array(16));
      value = "web-" + Array.from(bytes, function (byte) {
        return byte.toString(16).padStart(2, "0");
      }).join("");
      localStorage.setItem(ID_KEY, value);
    }
    return value;
  }

  // -- Requests --------------------------------------------------------------

  function failure(code) {
    var error = new Error(ERRORS[code] || code);
    error.code = code;
    return error;
  }

  async function api(path, options) {
    options = options || {};
    var headers = Object.assign({
      "Authorization": "Bearer " + token,
      "X-Web-Client-Id": clientId()
    }, options.headers);
    var response;
    try {
      response = await fetch(path, Object.assign({}, options, { headers: headers }));
    } catch (_) {
      throw failure("network");
    }
    var body = {};
    try { body = await response.json(); } catch (_) { /* empty body */ }
    if (!response.ok) throw failure(body.error || "HTTP " + response.status);
    return body;
  }

  function postJson(path, value) {
    return api(path, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(value)
    });
  }

  // -- Session ---------------------------------------------------------------

  function browserName() {
    var ua = navigator.userAgent;
    if (/iPhone|iPad/.test(ua)) return "iPhone / iPad 浏览器";
    if (/Android/.test(ua)) return "Android 浏览器";
    return "网页浏览器";
  }

  /** Only a rejected session needs a new scan; a lost connection does not. */
  function handleSessionError(error) {
    connected = false;
    if (error.code === "unauthorized" || error.code === "invalid_qr") {
      token = "";
      localStorage.removeItem(TOKEN_KEY);
      history.replaceState(null, "", location.pathname);
      $("workspace").hidden = true;
    }
    setStatus(error.message, "bad");
  }

  async function connect() {
    var pairKey = new URLSearchParams(location.hash.slice(1)).get("pair");
    if (pairKey) {
      var paired = await postJson("/web/api/pair", {
        key: pairKey, id: clientId(), name: browserName()
      });
      token = paired.token;
      localStorage.setItem(TOKEN_KEY, token);
      history.replaceState(null, "", location.pathname);
    }
    if (!token) throw failure("unauthorized");
    var info = await api("/web/api/info");
    $("computerName").textContent = "已连接 " + info.name;
    await refreshItems();
    connected = true;
    $("workspace").hidden = false;
    setStatus("已配对，可以开始传输", "ok");
  }

  async function poll() {
    if (!document.hidden) {
      try {
        if (connected) await refreshItems();
        else if (token || location.hash) await connect();
      } catch (error) {
        handleSessionError(error);
      }
    }
    setTimeout(poll, POLL_MS);
  }

  // -- Items shared by the computer --------------------------------------------

  async function refreshItems() {
    var data = await api("/web/api/items");
    var serialized = JSON.stringify(data.items || []);
    // Rebuilding unchanged rows would drop the reader's selection and scroll.
    if (serialized === lastItems) return;
    lastItems = serialized;
    renderItems(data.items || []);
  }

  function renderItems(items) {
    var root = $("items");
    root.replaceChildren();
    if (!items.length) {
      root.appendChild(make("p", "muted", "电脑还没有共享资料。"));
      return;
    }
    items.forEach(function (item) {
      var isFile = item.kind === "file";
      var row = make("div", "item");
      var content = make("div");
      content.appendChild(make("span", "pill",
        isFile ? "文件 · " + formatBytes(item.size) : "文字"));
      content.appendChild(make("div", "item-text", isFile ? item.fileName : item.text));
      row.appendChild(content);
      var button = make("button", "secondary", isFile ? "下载" : "复制");
      button.onclick = function () {
        if (isFile) download(item); else copyText(item.text || "");
      };
      row.appendChild(button);
      root.appendChild(row);
    });
  }

  async function copyText(value) {
    try {
      await navigator.clipboard.writeText(value);
    } catch (_) {
      // navigator.clipboard is unavailable on plain HTTP pages.
      var input = make("textarea");
      input.value = value;
      document.body.appendChild(input);
      input.select();
      var copied = document.execCommand("copy");
      input.remove();
      if (!copied) { setStatus("复制失败，请长按文字手动复制", "bad"); return; }
    }
    setStatus("文字已复制", "ok");
  }

  /** The browser downloads by itself, so large files never sit in page memory. */
  async function download(item) {
    try {
      var ticket = await postJson("/web/api/ticket", { id: item.id });
      var link = make("a");
      link.href = ticket.url;
      link.download = item.fileName;
      document.body.appendChild(link);
      link.click();
      link.remove();
      setStatus("已开始下载 " + item.fileName, "ok");
    } catch (error) {
      setStatus("下载失败：" + error.message, "bad");
    }
  }

  // -- Uploads -----------------------------------------------------------------

  function encodeName(value) {
    var binary = "";
    new TextEncoder().encode(value).forEach(function (byte) {
      binary += String.fromCharCode(byte);
    });
    return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  function addFiles(files) {
    if (!files.length) return;
    var batchId = clientId() + "-" + Date.now().toString(36);
    files.forEach(function (file) {
      var row = make("li");
      var line = make("div", "row");
      var bar = make("progress");
      bar.max = 1; bar.value = 0;
      var detail = make("span", "muted", "等待中 · " + formatBytes(file.size));
      var button = make("button", "secondary", "取消");
      line.appendChild(make("span", "name", file.name));
      line.appendChild(button);
      row.append(line, bar, detail);
      $("uploads").appendChild(row);
      var entry = { file: file, batchId: batchId, row: row, bar: bar, detail: detail, button: button };
      button.onclick = function () { cancelUpload(entry); };
      queue.push(entry);
    });
    runUploads();
  }

  function cancelUpload(entry) {
    entry.cancelled = true;
    if (entry.xhr) entry.xhr.abort();
    queue = queue.filter(function (other) { return other !== entry; });
    entry.row.remove();
  }

  async function runUploads() {
    if (uploading) return;
    uploading = true;
    var sent = 0, failed = 0;
    while (queue.length) {
      var entry = queue.shift();
      setStatus("正在发送 " + entry.file.name +
        (queue.length ? "，还有 " + queue.length + " 个等待" : ""));
      try {
        await upload(entry);
        entry.row.remove();
        sent++;
      } catch (error) {
        if (entry.cancelled) continue;
        failed++;
        showFailedUpload(entry, error);
      }
    }
    uploading = false;
    if (failed) setStatus(failed + " 个文件发送失败，可以点击重试", "bad");
    else if (sent) setStatus("已发送 " + sent + " 个文件到电脑", "ok");
    else setStatus("已取消发送");
  }

  function showFailedUpload(entry, error) {
    entry.detail.textContent = "失败：" + error.message;
    entry.button.textContent = "重试";
    entry.button.onclick = function () {
      entry.bar.value = 0;
      entry.detail.textContent = "等待中";
      entry.button.textContent = "取消";
      entry.button.onclick = function () { cancelUpload(entry); };
      queue.push(entry);
      runUploads();
    };
  }

  /** XMLHttpRequest because fetch cannot report upload progress. */
  function upload(entry) {
    return new Promise(function (resolve, reject) {
      var xhr = entry.xhr = new XMLHttpRequest();
      var started = Date.now();
      xhr.open("POST", "/web/api/upload");
      xhr.setRequestHeader("Authorization", "Bearer " + token);
      xhr.setRequestHeader("X-Web-Client-Id", clientId());
      xhr.setRequestHeader("Content-Type", entry.file.type || "application/octet-stream");
      xhr.setRequestHeader("X-File-Name-B64", encodeName(entry.file.name));
      xhr.setRequestHeader("X-Transfer-Batch-Id", entry.batchId);
      xhr.upload.onprogress = function (event) {
        if (!event.lengthComputable) return;
        entry.bar.value = event.loaded / event.total;
        var seconds = Math.max((Date.now() - started) / 1000, 0.1);
        entry.detail.textContent = formatBytes(event.loaded) + " / " +
          formatBytes(event.total) + " · " + formatBytes(event.loaded / seconds) + "/s";
      };
      xhr.onload = function () {
        var body = {};
        try { body = JSON.parse(xhr.responseText); } catch (_) { /* empty body */ }
        if (xhr.status >= 200 && xhr.status < 300) resolve(body);
        else reject(failure(body.error || "HTTP " + xhr.status));
      };
      xhr.onerror = function () { reject(failure("network")); };
      xhr.onabort = function () { reject(failure("incomplete_file")); };
      xhr.send(entry.file);
    });
  }

  // -- Page events -------------------------------------------------------------

  $("files").onchange = function () {
    addFiles(Array.from(this.files));
    this.value = "";
  };

  var dropzone = $("dropzone");
  ["dragenter", "dragover"].forEach(function (name) {
    dropzone.addEventListener(name, function (event) {
      event.preventDefault();
      dropzone.classList.add("over");
    });
  });
  ["dragleave", "drop"].forEach(function (name) {
    dropzone.addEventListener(name, function (event) {
      event.preventDefault();
      dropzone.classList.remove("over");
    });
  });
  dropzone.addEventListener("drop", function (event) {
    addFiles(Array.from(event.dataTransfer.files));
  });

  $("sendText").onclick = async function () {
    var text = $("text").value.trim();
    if (!text) { setStatus("请先输入文字", "bad"); return; }
    this.disabled = true;
    try {
      await postJson("/web/api/text", { text: text });
      $("text").value = "";
      setStatus("文字已发送到电脑", "ok");
    } catch (error) {
      setStatus("发送失败：" + error.message, "bad");
    } finally {
      this.disabled = false;
    }
  };

  window.addEventListener("beforeunload", function (event) {
    if (uploading) event.preventDefault();
  });

  connect().catch(handleSessionError).then(function () {
    setTimeout(poll, POLL_MS);
  });
})();
