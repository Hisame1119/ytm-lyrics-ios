import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import net from 'node:net';
import path from 'node:path';

const DEFAULT_ORIGIN = 'https://music.youtube.com';
const DEFAULT_WEB_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';
const GOOGLE_YTM_LOGIN_URL =
  'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F';

const SAPISID_KEYS = ['SAPISID', '__Secure-3PAPISID', '__Secure-1PAPISID'];
const SID_KEYS = ['SID', '__Secure-3PSID', '__Secure-1PSID'];

const PC_LOGIN_TIMEOUT_MS = 5 * 60 * 1000;
const PC_LOGIN_POLL_MS = 450;

/**
 * Raw Cookie ヘッダ（または Cookie: 接頭辞 / JSON エスケープ文字列）を正規化し、
 * SAPISID 系の値を抽出する。
 */
export function extractSapisidFromCookie(rawInput) {
  if (typeof rawInput !== 'string') return null;
  let normalized = rawInput.trim();
  if (!normalized) return null;

  if (normalized.startsWith('"') && normalized.endsWith('"')) {
    try {
      const decoded = JSON.parse(normalized);
      if (typeof decoded === 'string') {
        normalized = decoded.trim();
      }
    } catch {
      normalized = normalized.slice(1, -1).trim();
    }
  }

  if (normalized.toLowerCase().startsWith('cookie:')) {
    normalized = normalized.slice('cookie:'.length).trim();
  }
  normalized = normalized.replace(/[\r\n]+/g, '; ').trim();
  if (!normalized) return null;

  const map = new Map();
  for (const part of normalized.split(';')) {
    const trimmed = part.trim();
    if (!trimmed) continue;
    const eqIdx = trimmed.indexOf('=');
    if (eqIdx <= 0) continue;
    const name = trimmed.slice(0, eqIdx).trim();
    const value = trimmed.slice(eqIdx + 1).trim();
    if (!name || !value) continue;
    map.set(name, value);
  }

  for (const key of SAPISID_KEYS) {
    const sapisid = map.get(key);
    if (sapisid) {
      return { rawCookie: normalized, sapisid };
    }
  }
  return null;
}

/**
 * InnerTube 認証リクエスト向けの `SAPISIDHASH <unix_sec>_<sha1>` を生成する。
 */
export function buildSapisidAuthHeader(
  sapisid,
  origin = DEFAULT_ORIGIN,
  nowMs = Date.now(),
) {
  const timestampSec = Math.floor(nowMs / 1000);
  const raw = `${timestampSec} ${sapisid} ${origin}`;
  const digest = crypto.createHash('sha1').update(raw, 'utf8').digest('hex');
  return `SAPISIDHASH ${timestampSec}_${digest}`;
}

/**
 * CDP (`Storage.getCookies` / `Network.getAllCookies`) が返した Cookie 配列から
 * YouTube Music 用の `Cookie` ヘッダを構築する。
 * `SAPISID` 系と `SID` 系の両方が揃っている場合のみ有効結果を返す。
 */
export function buildCookieHeaderFromCdpCookies(cookies) {
  if (!Array.isArray(cookies) || cookies.length === 0) {
    return null;
  }

  const byName = new Map();
  for (const item of cookies) {
    if (!item || typeof item.name !== 'string' || typeof item.value !== 'string') {
      continue;
    }
    const name = item.name.trim();
    const value = item.value.trim();
    if (!name || !value) continue;

    const rawDomain = String(item.domain || '').toLowerCase().trim();
    const cleanDomain = rawDomain.startsWith('.') ? rawDomain.slice(1) : rawDomain;
    if (cleanDomain !== 'youtube.com' && !cleanDomain.endsWith('.youtube.com')) {
      continue;
    }

    const priority = cleanDomain === 'music.youtube.com' ? 2 : 1;
    const prev = byName.get(name);
    if (!prev || priority > prev.priority) {
      byName.set(name, { name, value, priority });
    }
  }

  let sapisid = null;
  for (const key of SAPISID_KEYS) {
    const entry = byName.get(key);
    if (entry?.value) {
      sapisid = entry.value;
      break;
    }
  }
  if (!sapisid) return null;

  let hasSid = false;
  for (const key of SID_KEYS) {
    if (byName.get(key)?.value) {
      hasSid = true;
      break;
    }
  }
  if (!hasSid) return null;

  const rawCookie = Array.from(byName.values())
    .map((entry) => `${entry.name}=${entry.value}`)
    .join('; ');

  return { rawCookie, sapisid };
}

function readRunsText(runsNode) {
  if (!runsNode || typeof runsNode !== 'object') return null;
  if (typeof runsNode.simpleText === 'string' && runsNode.simpleText.trim()) {
    return runsNode.simpleText.trim();
  }
  if (Array.isArray(runsNode.runs)) {
    const joined = runsNode.runs
      .map((r) => (r && typeof r.text === 'string' ? r.text : ''))
      .join('')
      .trim();
    return joined || null;
  }
  return null;
}

function findObjectByKey(node, targetKey) {
  if (!node || typeof node !== 'object') return null;
  if (Array.isArray(node)) {
    for (const item of node) {
      const found = findObjectByKey(item, targetKey);
      if (found) return found;
    }
    return null;
  }
  if (
    Object.prototype.hasOwnProperty.call(node, targetKey) &&
    node[targetKey] &&
    typeof node[targetKey] === 'object'
  ) {
    return node[targetKey];
  }
  for (const val of Object.values(node)) {
    const found = findObjectByKey(val, targetKey);
    if (found) return found;
  }
  return null;
}

/**
 * `account/account_menu` レスポンス JSON からアカウント名・ハンドル・アバター URL を抽出する。
 */
export function parseAccountMenuProfile(json) {
  const header = findObjectByKey(json, 'activeAccountHeaderRenderer');
  if (!header) return null;

  const accountName = readRunsText(header.accountName);
  const accountHandle =
    readRunsText(header.channelHandle) || readRunsText(header.email);
  const thumbs = header.accountPhoto?.thumbnails;
  const avatarUrl =
    Array.isArray(thumbs) && thumbs.length > 0 && typeof thumbs[thumbs.length - 1]?.url === 'string'
      ? thumbs[thumbs.length - 1].url
      : null;

  if (!accountName && !accountHandle && !avatarUrl) {
    return null;
  }
  return {
    accountName: accountName || 'YouTube Music',
    accountHandle: accountHandle || null,
    avatarUrl,
  };
}

function findBrowserExecutable() {
  const candidates = [
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    process.env.LOCALAPPDATA
      ? path.join(
          process.env.LOCALAPPDATA,
          'Google\\Chrome\\Application\\chrome.exe',
        )
      : null,
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  ].filter(Boolean);

  for (const candidate of candidates) {
    try {
      if (fs.existsSync(candidate)) {
        return candidate;
      }
    } catch {
      // 次候補を試す
    }
  }
  return null;
}

function getFreePort() {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.unref();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      const port = addr && typeof addr === 'object' ? addr.port : 0;
      srv.close(() => resolve(port));
    });
  });
}

async function fetchJsonWithTimeout(url, timeoutMs = 1500) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, { signal: controller.signal });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

function sendCdpCommand(wsUrl, method, params = {}, timeoutMs = 3000) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const ws = new WebSocket(wsUrl);
    const reqId = 1;

    const timer = setTimeout(() => {
      if (!settled) {
        settled = true;
        try {
          ws.close();
        } catch {}
        reject(new Error(`CDP timeout: ${method}`));
      }
    }, timeoutMs);

    ws.addEventListener('open', () => {
      ws.send(JSON.stringify({ id: reqId, method, params }));
    });

    ws.addEventListener('message', (event) => {
      if (settled) return;
      try {
        const msg = JSON.parse(String(event.data));
        if (msg.id !== reqId) return;
        settled = true;
        clearTimeout(timer);
        try {
          ws.close();
        } catch {}
        if (msg.error) {
          reject(new Error(msg.error.message || `CDP error: ${method}`));
        } else {
          resolve(msg.result || {});
        }
      } catch {
        // 無関係なイベントは無視する
      }
    });

    ws.addEventListener('error', (err) => {
      if (!settled) {
        settled = true;
        clearTimeout(timer);
        reject(err instanceof Error ? err : new Error(`CDP socket error: ${method}`));
      }
    });
  });
}

async function fetchAccountProfileFromUpstream({ rawCookie, sapisid }) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 5000);
  try {
    const response = await fetch(
      'https://music.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false',
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': DEFAULT_WEB_UA,
          Origin: DEFAULT_ORIGIN,
          Referer: `${DEFAULT_ORIGIN}/`,
          'X-Origin': DEFAULT_ORIGIN,
          'X-Goog-AuthUser': '0',
          'X-YouTube-Client-Name': '67',
          'X-YouTube-Client-Version': '1.20250101.01.00',
          Cookie: rawCookie,
          Authorization: buildSapisidAuthHeader(sapisid, DEFAULT_ORIGIN),
        },
        body: JSON.stringify({
          context: {
            client: {
              clientName: 'WEB_REMIX',
              clientVersion: '1.20250101.01.00',
              hl: 'ja',
              gl: 'JP',
            },
          },
          deviceTheme: 'DEVICE_THEME_SUPPORTED',
        }),
        signal: controller.signal,
      },
    );
    if (!response.ok) return null;
    const json = await response.json();
    return parseAccountMenuProfile(json);
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

function isMusicYtmPageUrl(rawUrl) {
  if (typeof rawUrl !== 'string') return false;
  try {
    const u = new URL(rawUrl);
    return u.hostname === 'music.youtube.com';
  } catch {
    return false;
  }
}

function isYouTubeAuthTransitionUrl(rawUrl) {
  if (typeof rawUrl !== 'string') return false;
  try {
    const u = new URL(rawUrl);
    return (
      u.hostname === 'accounts.youtube.com' &&
      u.pathname.startsWith('/accounts/SetSID')
    );
  } catch {
    return false;
  }
}

/**
 * サーバ側 YTM 認証セッション保存・プロキシ自動ヘッダ注入・PC ブラウザログインを管理する。
 */
export function createServerAuthManager({ rootDir }) {
  const authFilePath = path.join(rootDir, '.env.ytm_auth.json');
  const profileDirPath = path.join(rootDir, '.env.ytm_browser_profile');

  let cachedSession = null;
  let loadedFromDisk = false;

  let activeLogin = null;
  let lastPcLoginStatus = 'idle'; // idle | running | completed | cancelled | error
  let lastPcLoginMessage = '';

  async function ensureLoaded() {
    if (loadedFromDisk) return cachedSession;
    loadedFromDisk = true;
    try {
      const raw = await fsp.readFile(authFilePath, 'utf8');
      const parsed = JSON.parse(raw);
      if (
        parsed &&
        typeof parsed.rawCookie === 'string' &&
        typeof parsed.sapisid === 'string' &&
        parsed.rawCookie.length > 0 &&
        parsed.sapisid.length > 0
      ) {
        cachedSession = parsed;
      }
    } catch {
      cachedSession = null;
    }
    return cachedSession;
  }

  async function persistSession(session) {
    cachedSession = session;
    loadedFromDisk = true;
    await fsp.writeFile(authFilePath, JSON.stringify(session, null, 2), 'utf8');
  }

  function buildPublicStatus(session) {
    const signedIn = Boolean(session?.rawCookie && session?.sapisid);
    return {
      available: true,
      signedIn,
      accountName: signedIn ? session.accountName || null : null,
      accountHandle: signedIn ? session.accountHandle || null : null,
      avatarUrl: signedIn ? session.avatarUrl || null : null,
      savedAt: signedIn ? session.savedAt || null : null,
      pcLoginRunning: activeLogin !== null,
      pcLoginStatus: activeLogin !== null ? 'running' : lastPcLoginStatus,
      pcLoginMessage: lastPcLoginMessage || null,
    };
  }

  async function stopActiveLogin({ status, message, closeBrowser = true }) {
    const current = activeLogin;
    if (!current) {
      if (status) lastPcLoginStatus = status;
      if (message !== undefined) lastPcLoginMessage = message;
      return;
    }
    activeLogin = null;
    if (current.pollTimer) clearInterval(current.pollTimer);
    if (current.timeoutTimer) clearTimeout(current.timeoutTimer);
    if (status) lastPcLoginStatus = status;
    if (message !== undefined) lastPcLoginMessage = message;

    if (closeBrowser) {
      try {
        const version = await fetchJsonWithTimeout(
          `http://127.0.0.1:${current.port}/json/version`,
          1000,
        );
        if (version?.webSocketDebuggerUrl) {
          await sendCdpCommand(version.webSocketDebuggerUrl, 'Browser.close', {}, 1500);
        }
      } catch {
        // 終了時フォールバックへ進む
      }
      setTimeout(() => {
        try {
          if (current.child && !current.child.killed) {
            current.child.kill();
          }
        } catch {}
      }, 450);
    }
  }

  async function getSessionStatus() {
    const session = await ensureLoaded();
    return buildPublicStatus(session);
  }

  async function getInjectionHeaders(origin = DEFAULT_ORIGIN) {
    const session = await ensureLoaded();
    if (!session?.rawCookie || !session?.sapisid) {
      return null;
    }
    return {
      Cookie: session.rawCookie,
      Authorization: buildSapisidAuthHeader(session.sapisid, origin),
      'x-origin': origin,
      'x-goog-authuser': '0',
    };
  }

  async function saveManualCookie(rawCookieInput) {
    const extracted = extractSapisidFromCookie(rawCookieInput);
    if (!extracted) {
      return {
        ok: false,
        error: 'SAPISID または __Secure-3PAPISID が含まれていません',
      };
    }

    const profile = await fetchAccountProfileFromUpstream(extracted);
    const session = {
      rawCookie: extracted.rawCookie,
      sapisid: extracted.sapisid,
      accountName: profile?.accountName || null,
      accountHandle: profile?.accountHandle || null,
      avatarUrl: profile?.avatarUrl || null,
      savedAt: new Date().toISOString(),
    };
    await persistSession(session);
    lastPcLoginStatus = 'completed';
    lastPcLoginMessage = '認証情報を保存しました';
    return { ok: true, status: buildPublicStatus(session) };
  }

  async function clearSession() {
    await stopActiveLogin({
      status: 'idle',
      message: '',
      closeBrowser: true,
    });
    cachedSession = null;
    loadedFromDisk = true;
    await fsp.rm(authFilePath, { force: true }).catch(() => {});
    await fsp.rm(profileDirPath, { recursive: true, force: true }).catch(() => {});
    lastPcLoginStatus = 'idle';
    lastPcLoginMessage = '';
    return buildPublicStatus(null);
  }

  async function startPcBrowserLogin() {
    await ensureLoaded();
    if (activeLogin) {
      return {
        ok: true,
        status: buildPublicStatus(cachedSession),
      };
    }

    const executable = findBrowserExecutable();
    if (!executable) {
      lastPcLoginStatus = 'error';
      lastPcLoginMessage =
        'PC 上に Chrome / Microsoft Edge が見つかりませんでした';
      return {
        ok: false,
        error: lastPcLoginMessage,
        status: buildPublicStatus(cachedSession),
      };
    }

    const debugPort = await getFreePort();
    await fsp.mkdir(profileDirPath, { recursive: true });

    const args = [
      `--user-data-dir=${profileDirPath}`,
      `--remote-debugging-port=${debugPort}`,
      '--remote-allow-origins=*',
      '--no-first-run',
      '--no-default-browser-check',
      '--new-window',
      '--window-size=540,780',
      GOOGLE_YTM_LOGIN_URL,
    ];

    const child = spawn(executable, args, {
      detached: true,
      windowsHide: false,
      stdio: 'ignore',
    });
    child.unref();

    lastPcLoginStatus = 'running';
    lastPcLoginMessage =
      'PC 上に Google ログインウィンドウを開きました。ログイン完了後に自動で連携されます。';

    const state = {
      port: debugPort,
      child,
      pollTimer: null,
      timeoutTimer: null,
      checking: false,
    };
    activeLogin = state;

    child.once('exit', () => {
      if (activeLogin !== state) return;
      void stopActiveLogin({
        status: 'cancelled',
        message: 'ログインウィンドウが閉じられたためキャンセルされました',
        closeBrowser: false,
      });
    });

    state.timeoutTimer = setTimeout(() => {
      if (activeLogin !== state) return;
      void stopActiveLogin({
        status: 'error',
        message: 'ログインがタイムアウトしました（5分経過）。もう一度お試しください。',
        closeBrowser: true,
      });
    }, PC_LOGIN_TIMEOUT_MS);

    state.pollTimer = setInterval(async () => {
      if (activeLogin !== state || state.checking) return;
      state.checking = true;
      try {
        const targets = await fetchJsonWithTimeout(
          `http://127.0.0.1:${state.port}/json/list`,
          1200,
        );
        if (!Array.isArray(targets)) return;

        const ytmPage = targets.find(
          (t) =>
            t &&
            t.type === 'page' &&
            (isMusicYtmPageUrl(t.url) || isYouTubeAuthTransitionUrl(t.url)),
        );
        if (!ytmPage) return;

        const version = await fetchJsonWithTimeout(
          `http://127.0.0.1:${state.port}/json/version`,
          1200,
        );
        const wsUrl =
          version?.webSocketDebuggerUrl || ytmPage.webSocketDebuggerUrl;
        if (!wsUrl) return;

        let cookieResult = await sendCdpCommand(wsUrl, 'Storage.getCookies', {}, 2500).catch(
          () => null,
        );
        let parsed = buildCookieHeaderFromCdpCookies(cookieResult?.cookies);
        if (!parsed && ytmPage.webSocketDebuggerUrl) {
          cookieResult = await sendCdpCommand(
            ytmPage.webSocketDebuggerUrl,
            'Network.getAllCookies',
            {},
            2500,
          ).catch(() => null);
          parsed = buildCookieHeaderFromCdpCookies(cookieResult?.cookies);
        }
        if (!parsed) return;

        const session = {
          rawCookie: parsed.rawCookie,
          sapisid: parsed.sapisid,
          accountName: null,
          accountHandle: null,
          avatarUrl: null,
          savedAt: new Date().toISOString(),
        };
        await persistSession(session);
        await stopActiveLogin({
          status: 'completed',
          message: 'YouTube Music と連携しました',
          closeBrowser: true,
        });
        void fetchAccountProfileFromUpstream(parsed)
          .then(async (profile) => {
            if (!profile || cachedSession?.sapisid !== parsed.sapisid) return;
            await persistSession({
              ...cachedSession,
              accountName: profile.accountName || null,
              accountHandle: profile.accountHandle || null,
              avatarUrl: profile.avatarUrl || null,
            });
          })
          .catch(() => {});
      } catch {
        // 次回のポーリングで再試行する
      } finally {
        state.checking = false;
      }
    }, PC_LOGIN_POLL_MS);

    return {
      ok: true,
      status: buildPublicStatus(cachedSession),
    };
  }

  async function cancelPcBrowserLogin() {
    await stopActiveLogin({
      status: 'cancelled',
      message: 'PC ブラウザログインをキャンセルしました',
      closeBrowser: true,
    });
    return buildPublicStatus(cachedSession);
  }

  return {
    getSessionStatus,
    getInjectionHeaders,
    saveManualCookie,
    clearSession,
    startPcBrowserLogin,
    cancelPcBrowserLogin,
  };
}
