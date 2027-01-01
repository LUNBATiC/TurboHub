// TurboHub Bridge for Rex
// Receives the playback task TurboHub sends through rex://module-callback and plays it with Rex's own player.
// Engine 0.1.0+ (globalActions / URL Scheme callbacks). Verified against the official Rex module guide.

var WidgetMetadata = {
  id: "turbohub.bridge",
  title: "TurboHub 桥接",
  version: "0.1.0",
  requiredVersion: "0.1.0",
  contentType: "video",
  description: "接收 TurboHub 发送的影片、剧集与播放地址，在 Rex 内直接播放",
  author: "TurboHub",
  site: "https://github.com/LUNBATiC/TurboHub",
  detailCacheDuration: 0,
  globalActions: [
    { id: "ping", title: "连接测试", functionName: "ping" },
    { id: "ingest", title: "接收 TurboHub 播放任务", functionName: "ingest" },
    { id: "clear", title: "清空最近发送", functionName: "clearInbox" }
  ],
  modules: [
    { id: "inbox", title: "最近发送", functionName: "loadInbox", cacheDuration: 0 }
  ]
};

var HISTORY_KEY = "tx:hist";
var HISTORY_LIMIT = 20;

function isPlayableURL(value) {
  return typeof value === "string" && /^https?:\/\//i.test(value.trim());
}

function readHistory() {
  try {
    var raw = Widget.storage.get(HISTORY_KEY);
    if (!raw) return [];
    var value = typeof raw === "string" ? JSON.parse(raw) : raw;
    return Array.isArray(value) ? value : [];
  } catch (e) {
    return [];
  }
}

function writeHistory(entries) {
  Widget.storage.set(HISTORY_KEY, JSON.stringify(entries.slice(0, HISTORY_LIMIT)));
}

function hasKeys(object) {
  for (var key in object) {
    if (Object.prototype.hasOwnProperty.call(object, key)) return true;
  }
  return false;
}

function mergedHeaders(shared, extra) {
  var result = {};
  var key;
  if (shared) {
    for (key in shared) {
      if (Object.prototype.hasOwnProperty.call(shared, key)) result[key] = String(shared[key]);
    }
  }
  if (extra) {
    for (key in extra) {
      if (Object.prototype.hasOwnProperty.call(extra, key)) result[key] = String(extra[key]);
    }
  }
  return result;
}

// "S01E03 · 第 3 集" style numbering, so the episode order is obvious inside Rex as well.
function episodeLabel(item) {
  var season = Number(item.s) || 0;
  var episode = Number(item.e) || 0;
  var name = item.n || "";
  var code = "";
  if (season > 0 && episode > 0) {
    code = "S" + (season < 10 ? "0" : "") + season + "E" + (episode < 10 ? "0" : "") + episode;
  } else if (episode > 0) {
    code = "第 " + episode + " 集";
  }
  if (code && name && name.indexOf(code) !== 0) return code + " · " + name;
  return code || name || "播放";
}

function toEpisodeItems(entry) {
  var shared = entry.h || {};
  var items = [];
  (entry.eps || []).forEach(function (item, index) {
    if (!item || !isPlayableURL(item.u)) return;
    var key = item.i ? String(item.i) : String(entry.a) + ":" + index;
    var headers = mergedHeaders(shared, item.h);
    var episode = {
      id: key,
      type: "url",
      title: episodeLabel(item),
      videoUrl: item.u
    };
    var season = Number(item.s) || 0;
    var number = Number(item.e) || 0;
    if (season > 0) episode.season = season;
    if (number > 0) episode.episode = number;
    if (hasKeys(headers)) episode.customHeaders = headers;
    if (isPlayableURL(item.sub)) {
      var subtitleHeaders = mergedHeaders(null, item.sh);
      var subtitle = { url: item.sub, title: "外挂字幕", language: "zh-CN", isDefault: true };
      if (hasKeys(subtitleHeaders)) subtitle.customHeaders = subtitleHeaders;
      episode.externalSubtitles = [subtitle];
    }
    items.push(episode);
  });
  return items;
}

async function loadInbox() {
  var history = readHistory();
  if (!history.length) {
    return [{
      id: "turbohub:help",
      type: "url",
      link: "turbohub:help",
      title: "还没有收到播放任务",
      subtitle: "回到 TurboHub 选片，播放面板里选择 Rex",
      description: "TurboHub 会把当前影片、剧集编号和已解析的播放地址发送到这里。收到后点开本条目即可在 Rex 内播放。"
    }];
  }
  return history.map(function (entry) {
    var firstEpisode = (entry.eps && entry.eps[0]) || {};
    var parts = [];
    if (entry.line) parts.push(String(entry.line));
    var count = (entry.eps || []).length;
    if (count > 1) {
      parts.push("共 " + count + " 集");
    } else if (firstEpisode.e) {
      parts.push("第 " + firstEpisode.e + " 集");
    }
    var isSeries = (entry.eps || []).length > 1 || !!firstEpisode.s || !!firstEpisode.e;
    return {
      id: "turbohub:" + entry.a,
      type: "url",
      link: "turbohub:" + entry.a,
      title: entry.t || "TurboHub 播放任务",
      subtitle: parts.join(" · "),
      coverUrl: entry.p || undefined,
      description: entry.d || undefined,
      mediaType: isSeries ? "tv" : "movie"
    };
  });
}

async function loadDetail(link) {
  if (link === "turbohub:help") {
    return {
      id: "turbohub:help",
      type: "url",
      link: "turbohub:help",
      title: "还没有收到播放任务",
      description: "在 TurboHub 中打开影片，点播放，在播放面板里选择 Rex。TurboHub 会把当前剧集和已解析的播放地址发送到本模块，随后点开「最近发送」里的条目就能在 Rex 内播放。"
    };
  }
  var token = String(link || "").replace("turbohub:", "");
  var entry = null;
  var history = readHistory();
  for (var i = 0; i < history.length; i++) {
    if (String(history[i].a) === token) {
      entry = history[i];
      break;
    }
  }
  if (!entry) throw new Error("没有找到这条 TurboHub 播放记录，可能已在 TurboHub 或本模块中清空");
  var episodes = toEpisodeItems(entry);
  if (!episodes.length) throw new Error("这条记录里没有可播放的剧集，请在 TurboHub 重新发送");
  return {
    id: "turbohub:" + token,
    type: "url",
    link: link,
    title: entry.t || "TurboHub 播放任务",
    coverUrl: entry.p || undefined,
    description: entry.d || undefined,
    genreTitle: entry.line || undefined,
    episodeItems: episodes
  };
}

// Called by rex://module-callback?id=turbohub.bridge&action=ingest&t=<payload>.
// The payload is one JSON string; everything else arrives as plain query params.
async function ingest(params) {
  params = params || {};
  var raw = params.t || params.payload || "";
  var payload;
  if (!raw) {
    return { message: "没有收到 TurboHub 的数据。请在 TurboHub 的播放面板里选择 Rex。" };
  }
  try {
    payload = typeof raw === "string" ? JSON.parse(raw) : raw;
  } catch (e) {
    return { message: "收到的数据无法解析，请在 TurboHub 重新点一次播放" };
  }
  if (!payload || !payload.t || !Array.isArray(payload.eps) || !payload.eps.length) {
    return { message: "收到的播放任务不完整，请在 TurboHub 重新点一次播放" };
  }
  payload.eps = payload.eps.filter(function (item) { return item && isPlayableURL(item.u); });
  if (!payload.eps.length) {
    return { message: "收到的剧集地址无效，请在 TurboHub 重新点一次播放" };
  }
  var token = String(payload.a || params.session || String(Date.now()));
  payload.a = token;
  var history = readHistory();
  var kept = history.filter(function (item) { return String(item.a) !== token; });
  kept.unshift(payload);
  writeHistory(kept);
  var first = payload.eps[0] || {};
  return {
    message: "已收到《" + payload.t + "》" + episodeLabel(first) + "，打开「最近发送」即可播放",
    refresh: true
  };
}

async function ping(params) {
  params = params || {};
  var history = readHistory();
  return {
    message: "TurboHub 桥接运行正常 · 最近发送 " + history.length + " 条" + (params.from ? " · 来源 " + params.from : ""),
    refresh: true
  };
}

async function clearInbox() {
  Widget.storage.remove(HISTORY_KEY);
  return { message: "已清空最近发送", refresh: true };
}
