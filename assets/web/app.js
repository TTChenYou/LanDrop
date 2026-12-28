(function () {
  "use strict";

  var TOKEN_KEY = "landrop.web.token.v1";
  var ID_KEY = "landrop.web.id.v1";
  var POLL_MS = 3000;
  /** Error codes of the computer and the text that explains them. */
  var ERRORS = {
    unauthorized: "errorUnauthorized",
    invalid_qr: "errorInvalidQr",
    too_many_attempts: "errorTooManyAttempts",
    invalid_file_size: "errorFileTooLarge",
    file_too_large: "errorFileTooLarge",
    insufficient_storage: "errorInsufficientStorage",
    storage_unavailable: "errorStorageUnavailable",
    file_not_found: "errorFileNotFound",
    incomplete_file: "errorIncompleteFile",
    cancelled_by_receiver: "errorCancelledByReceiver",
    network: "errorNetwork"
  };

  var t = window.LanDropPage.text;
  var token = localStorage.getItem(TOKEN_KEY) || "";
  var connected = false;
  var computerName = "";
  var items = [];
  var queue = [];
  var entries = [];
  var uploading = false;
  var androidApp = null;
  /** Returns the current message, so that it follows a change of language. */
  var statusText = function () { return ""; };

  function $(id) { return document.getElementById(id); }

  /** [text] is evaluated again when another language is chosen. */
  function setStatus(text, kind) {
    statusText = text;
    $("status").textContent = text();
    $("status").className = kind || "";
  }

  function say(key, values, kind) {
    setStatus(function () { return t(key, values); }, kind);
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
    var error = new Error(code);
    error.code = code;
    return error;
  }

  function errorText(error) {
    var code = error.code || error.message;
    return ERRORS[code] ? t(ERRORS[code]) : t("errorUnexpected", { code: code });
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

  function firstMatch(names) {
    var found = names.find(function (entry) {
      return entry[1].test(navigator.userAgent);
    });
    return found ? found[0] : null;
  }

  /** The name that the computer shows, readable in every language. */
  function browserName() {
    return [
      firstMatch([
        ["iPhone", /iPhone/], ["iPad", /iPad/], ["Android", /Android/],
        ["Windows", /Windows/], ["Mac", /Macintosh/], ["Linux", /Linux/]
      ]),
      firstMatch([
        ["WeChat", /MicroMessenger/], ["Edge", /Edg(A|iOS)?\//],
        ["Samsung Internet", /SamsungBrowser/], ["Firefox", /Firefox|FxiOS/],
        ["Chrome", /Chrome|CriOS/], ["Safari", /Safari/]
      ]) || "Browser"
    ].filter(Boolean).join(" · ");
  }

  function renderComputerName() {
    $("computerName").textContent =
      computerName ? t("connectedTo", { name: computerName }) : t("tagline");
  }

  /** Only a rejected session needs a new scan; a lost connection does not. */
  function handleSessionError(error) {
    connected = false;
    if (error.code === "unauthorized" || error.code === "invalid_qr") {
      token = "";
      computerName = "";
      localStorage.removeItem(TOKEN_KEY);
      history.replaceState(null, "", location.pathname);
      $("workspace").hidden = true;
      renderComputerName();
    }
    setStatus(function () { return errorText(error); }, "bad");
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
    computerName = (await api("/web/api/info")).name;
    renderComputerName();
    await refreshItems();
    connected = true;
    $("workspace").hidden = false;
    say("paired", null, "ok");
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

  // -- Android app -------------------------------------------------------------

  /** Needs no pairing, so the app can be installed at any time. */
  async function offerAndroidApp() {
    if (!/Android/.test(navigator.userAgent)) return;
    try {
      var app = await api("/web/api/android");
      androidApp = app.url ? app : null;
    } catch (_) {
      return; // Everything else on the page works without it.
    }
    renderAndroidApp();
  }

  function renderAndroidApp() {
    $("android").hidden = !androidApp;
    if (!androidApp) return;
    // Chat apps open links in a browser of their own, without downloads.
    var insideApp = /MicroMessenger|QQ\/|\bLine\/|KAKAOTALK|; wv\)/
      .test(navigator.userAgent);
    var link = $("androidLink");
    link.href = androidApp.url;
    link.replaceChildren(
      make("span", "", t("androidDownload")),
      make("small", "", androidApp.version + " · " + formatBytes(androidApp.size))
    );
    $("androidHint").textContent = t(insideApp ? "androidInApp" : "androidHint");
  }

  // -- Items shared by the computer --------------------------------------------

  async function refreshItems() {
    var latest = (await api("/web/api/items")).items || [];
    // Rebuilding unchanged rows would drop the reader's selection and scroll.
    if (JSON.stringify(latest) === JSON.stringify(items)) return;
    items = latest;
    renderItems();
  }

  function renderItems() {
    var root = $("items");
    root.replaceChildren();
    if (!items.length) {
      root.appendChild(make("p", "muted", t("sharedEmpty")));
      return;
    }
    items.forEach(function (item) {
      var isFile = item.kind === "file";
      var row = make("div", "item");
      var content = make("div");
      content.appendChild(make("span", "pill",
        isFile ? t("fileItem", { size: formatBytes(item.size) }) : t("textItem")));
      content.appendChild(make("div", "item-text", isFile ? item.fileName : item.text));
      row.appendChild(content);
      var button = make("button", "secondary", t(isFile ? "download" : "copy"));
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
      if (!copied) { say("copyFailed", null, "bad"); return; }
    }
    say("copied", null, "ok");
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
      say("downloadStarted", { name: item.fileName }, "ok");
    } catch (error) {
      sayError("downloadFailed", error);
    }
  }

  function sayError(key, error) {
    setStatus(function () { return t(key, { error: errorText(error) }); }, "bad");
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
      var detail = make("span", "muted");
      var button = make("button", "secondary");
      line.appendChild(make("span", "name", file.name));
      line.appendChild(button);
      row.append(line, bar, detail);
      $("uploads").appendChild(row);
      var entry = { file: file, batchId: batchId, row: row, bar: bar, detail: detail, button: button };
      button.onclick = function () {
        if (entry.error) retryUpload(entry); else cancelUpload(entry);
      };
      renderUpload(entry);
      entries.push(entry);
      queue.push(entry);
    });
    runUploads();
  }

  function renderUpload(entry) {
    entry.button.textContent = t(entry.error ? "retry" : "cancel");
    if (entry.error) {
      entry.detail.textContent = t("uploadFailed", { error: errorText(entry.error) });
    } else if (entry.progress) {
      entry.detail.textContent = entry.progress;
    } else {
      entry.detail.textContent = t("waiting", { size: formatBytes(entry.file.size) });
    }
  }

  function removeUpload(entry) {
    entries = entries.filter(function (other) { return other !== entry; });
    queue = queue.filter(function (other) { return other !== entry; });
    entry.row.remove();
  }

  function cancelUpload(entry) {
    entry.cancelled = true;
    if (entry.xhr) entry.xhr.abort();
    removeUpload(entry);
  }

  function retryUpload(entry) {
    entry.error = null;
    entry.progress = "";
    entry.bar.value = 0;
    renderUpload(entry);
    queue.push(entry);
    runUploads();
  }

  async function runUploads() {
    if (uploading) return;
    uploading = true;
    var sent = 0, failed = 0;
    while (queue.length) {
      var entry = queue.shift();
      say(queue.length ? "sendingMore" : "sending",
        { name: entry.file.name, count: queue.length });
      try {
        await upload(entry);
        removeUpload(entry);
        sent++;
      } catch (error) {
        if (entry.cancelled) continue;
        failed++;
        entry.error = error;
        renderUpload(entry);
      }
    }
    uploading = false;
    if (failed) say("failedFiles", { count: failed }, "bad");
    else if (sent) say("sentFiles", { count: sent }, "ok");
    else say("sendCancelled");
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
        entry.progress = formatBytes(event.loaded) + " / " +
          formatBytes(event.total) + " · " + formatBytes(event.loaded / seconds) + "/s";
        renderUpload(entry);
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
    if (!text) { say("enterText", null, "bad"); return; }
    this.disabled = true;
    try {
      await postJson("/web/api/text", { text: text });
      $("text").value = "";
      say("textSent", null, "ok");
    } catch (error) {
      sayError("sendFailed", error);
    } finally {
      this.disabled = false;
    }
  };

  window.addEventListener("beforeunload", function (event) {
    if (uploading) event.preventDefault();
  });

  window.LanDropPage.start();
  window.LanDropPage.onLanguageChange(function () {
    $("status").textContent = statusText();
    renderComputerName();
    renderAndroidApp();
    renderItems();
    entries.forEach(renderUpload);
  });
  renderComputerName();
  renderItems();
  say("pairing");
  offerAndroidApp();
  connect().catch(handleSessionError).then(function () {
    setTimeout(poll, POLL_MS);
  });
})();
