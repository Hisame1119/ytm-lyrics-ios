import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const DEFAULT_BUNDLE_ID = 'io.github.hisame1119.ytmLyricsIos';
const DEFAULT_APP_NAME = 'YTM Lyrics';
const IPA_FILENAME = 'ytm-lyrics-ios.ipa';
const ICON_FILENAME = 'icon.png';
const METADATA_FILENAME = 'metadata.json';

function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function normalizeOrigin(rawOrigin) {
  const trimmed = String(rawOrigin || 'https://ytm.hisameria.com').trim();
  return trimmed.replace(/\/+$/, '');
}

function formatBytes(bytes) {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

function formatJstTimestamp(isoString) {
  const date = new Date(isoString);
  if (Number.isNaN(date.getTime())) return String(isoString ?? '');
  return new Intl.DateTimeFormat('ja-JP', {
    timeZone: 'Asia/Tokyo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  }).format(date);
}

function buildVersionDescription(metadata) {
  const parts = [];
  if (metadata.commitTitle) {
    parts.push(metadata.commitTitle);
  }
  const refs = [];
  if (metadata.headSha) {
    refs.push(`commit ${String(metadata.headSha).slice(0, 7)}`);
  }
  if (metadata.runNumber) {
    refs.push(`CI #${metadata.runNumber}`);
  }
  if (refs.length > 0) {
    parts.push(`(${refs.join(' / ')})`);
  }
  if (parts.length === 0) {
    return 'YouTube Music × Better Lyrics / Unison 同期歌詞対応 iOS クライアント（未署名 IPA）';
  }
  return parts.join(' ');
}

/**
 * AltStore / SideStore 2.0 互換のソース JSON を組み立てる。
 */
export function buildAltStoreSource({ publicOrigin, metadata, ipaStat }) {
  const origin = normalizeOrigin(publicOrigin);
  const name = metadata?.name || DEFAULT_APP_NAME;
  const bundleIdentifier = metadata?.bundleIdentifier || DEFAULT_BUNDLE_ID;
  const version = String(metadata?.version || '1.0.0');
  const buildVersion = String(metadata?.buildVersion || '1');
  const minOSVersion = String(metadata?.minOSVersion || '16.0');
  const size = Number.isFinite(ipaStat?.size)
    ? ipaStat.size
    : Number(metadata?.size || 0);
  const isoDate =
    metadata?.updatedAt ||
    (ipaStat?.mtime ? ipaStat.mtime.toISOString() : new Date().toISOString());
  const versionDescription = buildVersionDescription(metadata || {});
  const iconURL = `${origin}/${ICON_FILENAME}`;
  const downloadURL = `${origin}/${IPA_FILENAME}?b=${encodeURIComponent(buildVersion)}`;

  const versionEntry = {
    version,
    buildVersion,
    date: isoDate,
    localizedDescription: versionDescription,
    downloadURL,
    size,
    minOSVersion,
  };

  return {
    name,
    identifier: 'io.github.hisame1119.ytm-lyrics-source',
    subtitle: 'YouTube Music × Better Lyrics / Unison',
    description:
      'YTM Lyrics の SideStore / AltStore 向け配布ソースです。新しいビルドが公開されるとアプリ内でアップデートを確認できます。',
    iconURL,
    tintColor: '#FF2D55',
    featuredApps: [bundleIdentifier],
    apps: [
      {
        name,
        bundleIdentifier,
        developerName: 'Hisame1119',
        subtitle: '同期歌詞・音節ハイライト対応 YouTube Music プレイヤー',
        localizedDescription:
          'YouTube Music の楽曲再生に加え、Unison / LyricsPlus / LRCLIB を用いた単語・音節同期歌詞や動的背景を楽しめる非公式 iOS クライアントです（SideStore / AltStore / Sideloadly 等の個人署名ツールでインストールしてください）。',
        iconURL,
        tintColor: '#FF2D55',
        category: 'music',
        version,
        buildVersion,
        versionDate: isoDate,
        versionDescription,
        downloadURL,
        size,
        minOSVersion,
        versions: [versionEntry],
        appPermissions: {
          entitlements: [],
          privacy: {},
        },
      },
    ],
  };
}

/**
 * ブラウザ向けの iOS サイドロード配布ランディングページを生成する。
 */
export function renderLandingHtml({
  publicOrigin,
  metadata,
  ipaStat,
  iconAvailable,
}) {
  const origin = normalizeOrigin(publicOrigin);
  const sourceUrl = `${origin}/source.json`;
  const ipaAvailable = Boolean(ipaStat && ipaStat.size > 0);
  const name = metadata?.name || DEFAULT_APP_NAME;
  const bundleId = metadata?.bundleIdentifier || DEFAULT_BUNDLE_ID;
  const version = String(metadata?.version || '1.0.0');
  const buildVersion = String(metadata?.buildVersion || '1');
  const minOSVersion = String(metadata?.minOSVersion || '16.0');
  const size = ipaAvailable ? ipaStat.size : Number(metadata?.size || 0);
  const updatedAt =
    metadata?.updatedAt || (ipaStat?.mtime ? ipaStat.mtime.toISOString() : '');
  const sha256 = String(metadata?.sha256 || '');
  const commitTitle = String(metadata?.commitTitle || '');
  const headSha = String(metadata?.headSha || '');
  const sideStoreHref = `sidestore://source?url=${encodeURIComponent(sourceUrl)}`;
  const altStoreHref = `altstore://source?url=${encodeURIComponent(sourceUrl)}`;
  const ipaHref = `/${IPA_FILENAME}?b=${encodeURIComponent(buildVersion)}`;

  return `<!doctype html>
<html lang="ja">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <title>${escapeHtml(name)} — iOS サイドロード配布</title>
  ${iconAvailable ? '<link rel="icon" type="image/png" href="/icon.png">' : ''}
  ${iconAvailable ? '<link rel="apple-touch-icon" href="/icon.png">' : ''}
  <meta name="theme-color" content="#07070b">
  <style>
    :root {
      color-scheme: dark;
      --bg: #07070b;
      --card: rgba(22, 22, 32, 0.78);
      --border: rgba(255, 255, 255, 0.12);
      --text: #f5f5f7;
      --muted: rgba(245, 245, 247, 0.68);
      --accent: #ff2d55;
      --accent-soft: rgba(255, 45, 85, 0.18);
      --ok: #4ade80;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      min-height: 100svh;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Hiragino Sans", "Noto Sans JP", sans-serif;
      color: var(--text);
      background:
        radial-gradient(640px 420px at 15% -10%, rgba(255, 45, 85, 0.28), transparent 65%),
        radial-gradient(540px 400px at 90% 10%, rgba(99, 102, 241, 0.24), transparent 65%),
        var(--bg);
      padding: max(20px, env(safe-area-inset-top)) 16px max(32px, env(safe-area-inset-bottom));
      line-height: 1.55;
    }
    .wrap {
      max-width: 680px;
      margin: 0 auto;
      display: grid;
      gap: 16px;
    }
    .card {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 22px;
      padding: 20px;
      backdrop-filter: blur(18px);
      -webkit-backdrop-filter: blur(18px);
    }
    .hero {
      display: flex;
      gap: 16px;
      align-items: center;
    }
    .icon {
      width: 76px;
      height: 76px;
      border-radius: 18px;
      border: 1px solid rgba(255,255,255,0.16);
      flex-shrink: 0;
      object-fit: cover;
      background: rgba(255,255,255,0.06);
    }
    h1 {
      margin: 0 0 4px;
      font-size: 23px;
      line-height: 1.2;
      letter-spacing: -0.02em;
    }
    .subtitle {
      margin: 0;
      color: var(--muted);
      font-size: 13.5px;
    }
    .badges {
      margin-top: 10px;
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
    }
    .badge {
      font-size: 11.5px;
      font-weight: 600;
      padding: 3px 9px;
      border-radius: 999px;
      background: rgba(255,255,255,0.08);
      border: 1px solid rgba(255,255,255,0.1);
      color: var(--text);
    }
    .badge.accent {
      background: var(--accent-soft);
      border-color: rgba(255, 45, 85, 0.4);
      color: #ff8099;
    }
    .actions {
      display: grid;
      gap: 10px;
      margin-top: 18px;
    }
    .btn {
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 8px;
      min-height: 48px;
      padding: 12px 16px;
      border-radius: 14px;
      font-weight: 700;
      font-size: 15px;
      text-decoration: none;
      border: 1px solid transparent;
      cursor: pointer;
      transition: transform 0.12s ease, opacity 0.12s ease;
    }
    .btn:active { transform: scale(0.985); }
    .btn-primary {
      background: linear-gradient(135deg, #ff2d55, #e11d48);
      color: #fff;
      box-shadow: 0 8px 24px rgba(255, 45, 85, 0.32);
    }
    .btn-secondary {
      background: rgba(255, 255, 255, 0.1);
      border-color: rgba(255, 255, 255, 0.14);
      color: var(--text);
    }
    .btn-disabled {
      opacity: 0.45;
      pointer-events: none;
    }
    .split {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 10px;
    }
    @media (max-width: 480px) {
      .split { grid-template-columns: 1fr; }
    }
    .source-box {
      margin-top: 16px;
      padding: 12px;
      border-radius: 14px;
      background: rgba(0, 0, 0, 0.32);
      border: 1px solid rgba(255,255,255,0.08);
    }
    .source-label {
      font-size: 12px;
      color: var(--muted);
      margin-bottom: 6px;
    }
    .source-row {
      display: flex;
      gap: 8px;
      align-items: center;
    }
    .source-input {
      flex: 1;
      min-width: 0;
      background: transparent;
      border: none;
      color: var(--text);
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 12.5px;
      outline: none;
    }
    .copy-btn {
      background: rgba(255,255,255,0.12);
      color: var(--text);
      border: 1px solid rgba(255,255,255,0.14);
      border-radius: 10px;
      padding: 6px 11px;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
      white-space: nowrap;
    }
    h2 {
      margin: 0 0 10px;
      font-size: 16px;
      letter-spacing: -0.01em;
    }
    .meta-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
      gap: 10px;
      margin-top: 8px;
    }
    .meta-item {
      padding: 10px 12px;
      border-radius: 12px;
      background: rgba(255,255,255,0.04);
      border: 1px solid rgba(255,255,255,0.06);
    }
    .meta-k {
      font-size: 11px;
      color: var(--muted);
    }
    .meta-v {
      font-size: 13.5px;
      font-weight: 600;
      word-break: break-all;
    }
    ol, ul {
      margin: 8px 0 0;
      padding-left: 20px;
      color: var(--muted);
      font-size: 13.5px;
    }
    li + li { margin-top: 6px; }
    code {
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 12px;
      background: rgba(255,255,255,0.08);
      padding: 1px 5px;
      border-radius: 5px;
      color: var(--text);
    }
    .status-warn {
      margin-top: 12px;
      padding: 10px 12px;
      border-radius: 12px;
      background: rgba(248, 113, 113, 0.14);
      border: 1px solid rgba(248, 113, 113, 0.36);
      font-size: 13px;
      color: #fecaca;
    }
  </style>
</head>
<body>
  <main class="wrap">
    <section class="card">
      <div class="hero">
        ${iconAvailable ? '<img class="icon" src="/icon.png" alt="YTM Lyrics アイコン">' : ''}
        <div>
          <h1>${escapeHtml(name)}</h1>
          <p class="subtitle">YouTube Music × Better Lyrics / Unison iOS クライアント</p>
          <div class="badges">
            <span class="badge accent">v${escapeHtml(version)} (Build ${escapeHtml(buildVersion)})</span>
            <span class="badge">iOS ${escapeHtml(minOSVersion)}+</span>
            <span class="badge">${escapeHtml(formatBytes(size))}</span>
          </div>
        </div>
      </div>

      ${ipaAvailable ? '' : '<div class="status-warn">現在 IPA ファイルを準備中です。しばらく待ってから再読み込みしてください。</div>'}

      <div class="actions">
        <a class="btn btn-primary${ipaAvailable ? '' : ' btn-disabled'}" href="${escapeHtml(sideStoreHref)}">
          SideStore にソースを追加（おすすめ）
        </a>
        <div class="split">
          <a class="btn btn-secondary${ipaAvailable ? '' : ' btn-disabled'}" href="${escapeHtml(altStoreHref)}">
            AltStore にソースを追加
          </a>
          <a class="btn btn-secondary${ipaAvailable ? '' : ' btn-disabled'}" href="${escapeHtml(ipaHref)}" download="${escapeHtml(IPA_FILENAME)}">
            IPA を直接ダウンロード
          </a>
        </div>
      </div>

      <div class="source-box">
        <div class="source-label">SideStore / AltStore ソース URL（手動追加用）</div>
        <div class="source-row">
          <input id="src-url" class="source-input" type="text" readonly value="${escapeHtml(sourceUrl)}">
          <button id="copy-btn" class="copy-btn" type="button">コピー</button>
        </div>
      </div>
    </section>

    <section class="card">
      <h2>ビルド情報</h2>
      <div class="meta-grid">
        <div class="meta-item">
          <div class="meta-k">Bundle ID</div>
          <div class="meta-v">${escapeHtml(bundleId)}</div>
        </div>
        <div class="meta-item">
          <div class="meta-k">更新日時 (JST)</div>
          <div class="meta-v">${escapeHtml(updatedAt ? formatJstTimestamp(updatedAt) : '未記録')}</div>
        </div>
        ${commitTitle ? `<div class="meta-item"><div class="meta-k">最新ビルド変更</div><div class="meta-v">${escapeHtml(commitTitle)}${headSha ? ` (${escapeHtml(headSha.slice(0, 7))})` : ''}</div></div>` : ''}
        ${sha256 ? `<div class="meta-item"><div class="meta-k">SHA-256</div><div class="meta-v">${escapeHtml(sha256.slice(0, 16))}…</div></div>` : ''}
      </div>
    </section>

    <section class="card">
      <h2>インストール手順</h2>
      <ol>
        <li><strong>SideStore / AltStore をお使いの場合:</strong> iPhone の Safari でこのページを開き、「SideStore にソースを追加」（または AltStore）をタップしてソースを登録します。ソースを登録すると、新バージョン公開時にアプリ内から更新できます。</li>
        <li><strong>Sideloadly 等で直接入れる場合:</strong>「IPA を直接ダウンロード」から <code>${escapeHtml(IPA_FILENAME)}</code> を取得し、ご自身の Apple ID で署名してインストールしてください。</li>
        <li><strong>ログインについて:</strong> 配布中の IPA 自体は未署名・アカウント情報を含まないクリーンなビルドです。インストール後、アプリ内「設定 → Google でログイン」からご自身の YouTube Music アカウントにサインインできます。</li>
      </ol>
    </section>
  </main>

  <script>
    const copyBtn = document.getElementById('copy-btn');
    const srcInput = document.getElementById('src-url');
    if (copyBtn && srcInput) {
      copyBtn.addEventListener('click', async () => {
        try {
          await navigator.clipboard.writeText(srcInput.value);
          copyBtn.textContent = 'コピー済み';
          setTimeout(() => { copyBtn.textContent = 'コピー'; }, 1600);
        } catch {
          srcInput.select();
          document.execCommand('copy');
          copyBtn.textContent = 'コピー済み';
          setTimeout(() => { copyBtn.textContent = 'コピー'; }, 1600);
        }
      });
    }
  </script>
</body>
</html>
`;
}

function readMetadata(dataDir) {
  const metadataPath = path.join(dataDir, METADATA_FILENAME);
  try {
    if (!fs.existsSync(metadataPath)) return {};
    const parsed = JSON.parse(fs.readFileSync(metadataPath, 'utf8'));
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
}

function statFileSafe(filePath) {
  try {
    const st = fs.statSync(filePath);
    return st.isFile() ? st : null;
  } catch {
    return null;
  }
}

function parseByteRange(rangeHeader, totalSize) {
  if (!rangeHeader || typeof rangeHeader !== 'string') return null;
  const match = /^bytes=(\d*)-(\d*)$/i.exec(rangeHeader.trim());
  if (!match) return { invalid: true };
  const rawStart = match[1];
  const rawEnd = match[2];
  if (rawStart === '' && rawEnd === '') return { invalid: true };

  let start;
  let end;
  if (rawStart === '') {
    const suffixLen = Number(rawEnd);
    if (!Number.isInteger(suffixLen) || suffixLen <= 0) {
      return { invalid: true };
    }
    start = Math.max(0, totalSize - suffixLen);
    end = totalSize - 1;
  } else {
    start = Number(rawStart);
    end = rawEnd === '' ? totalSize - 1 : Number(rawEnd);
  }

  if (
    !Number.isInteger(start) ||
    !Number.isInteger(end) ||
    start < 0 ||
    start >= totalSize ||
    end < start
  ) {
    return { unsatisfiable: true };
  }

  return {
    start,
    end: Math.min(end, totalSize - 1),
  };
}

function writeCommonHeaders(res) {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Frame-Options', 'DENY');
}

function sendJson(res, statusCode, payload, extraHeaders = {}) {
  const body = `${JSON.stringify(payload, null, 2)}\n`;
  writeCommonHeaders(res);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body, 'utf8'),
    ...extraHeaders,
  });
  res.end(body);
}

/**
 * 公開用の iOS IPA / SideStore・AltStore ソース配布 HTTP サーバーを生成する。
 */
export function createSideloadServer({
  dataDir = process.env.SIDELOAD_DATA_DIR || '/home/ria/www/ytm-sideload',
  publicOrigin = process.env.SIDELOAD_PUBLIC_ORIGIN ||
    'https://ytm.hisameria.com',
} = {}) {
  const resolvedDir = path.resolve(dataDir);
  const origin = normalizeOrigin(publicOrigin);

  return http.createServer((req, res) => {
    const method = (req.method || 'GET').toUpperCase();
    if (method !== 'GET' && method !== 'HEAD') {
      writeCommonHeaders(res);
      res.writeHead(405, {
        Allow: 'GET, HEAD',
        'Content-Type': 'text/plain; charset=utf-8',
      });
      res.end('Method Not Allowed');
      return;
    }

    let pathname = '/';
    try {
      const parsed = new URL(req.url || '/', 'http://localhost');
      pathname = decodeURIComponent(parsed.pathname);
    } catch {
      writeCommonHeaders(res);
      res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Bad Request');
      return;
    }

    const ipaPath = path.join(resolvedDir, IPA_FILENAME);
    const iconPath = path.join(resolvedDir, ICON_FILENAME);
    const ipaStat = statFileSafe(ipaPath);
    const iconStat = statFileSafe(iconPath);
    const metadata = readMetadata(resolvedDir);

    if (pathname === '/healthz') {
      const ok = Boolean(ipaStat && ipaStat.size > 0);
      sendJson(
        res,
        ok ? 200 : 503,
        {
          ok,
          ipaAvailable: ok,
          version: metadata.version || null,
          buildVersion: metadata.buildVersion || null,
          size: ipaStat?.size ?? 0,
          updatedAt: metadata.updatedAt || null,
        },
        { 'Cache-Control': 'no-store' },
      );
      return;
    }

    if (pathname === '/') {
      const html = renderLandingHtml({
        publicOrigin: origin,
        metadata,
        ipaStat,
        iconAvailable: Boolean(iconStat),
      });
      writeCommonHeaders(res);
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Content-Length': Buffer.byteLength(html, 'utf8'),
        'Cache-Control': 'public, max-age=60',
      });
      res.end(method === 'HEAD' ? undefined : html);
      return;
    }

    if (pathname === '/source.json' || pathname === '/apps.json') {
      if (!ipaStat || ipaStat.size <= 0) {
        sendJson(
          res,
          503,
          { error: 'IPA is not published yet' },
          { 'Cache-Control': 'no-store', 'Access-Control-Allow-Origin': '*' },
        );
        return;
      }
      const sourcePayload = buildAltStoreSource({
        publicOrigin: origin,
        metadata,
        ipaStat,
      });
      const body = `${JSON.stringify(sourcePayload, null, 2)}\n`;
      writeCommonHeaders(res);
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Content-Length': Buffer.byteLength(body, 'utf8'),
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'public, max-age=60',
      });
      res.end(method === 'HEAD' ? undefined : body);
      return;
    }

    if (pathname === `/${ICON_FILENAME}`) {
      if (!iconStat) {
        writeCommonHeaders(res);
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('Not Found');
        return;
      }
      writeCommonHeaders(res);
      res.writeHead(200, {
        'Content-Type': 'image/png',
        'Content-Length': iconStat.size,
        'Cache-Control': 'public, max-age=86400',
      });
      if (method === 'HEAD') {
        res.end();
        return;
      }
      fs.createReadStream(iconPath).pipe(res);
      return;
    }

    if (pathname === `/${IPA_FILENAME}`) {
      if (!ipaStat || ipaStat.size <= 0) {
        writeCommonHeaders(res);
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('IPA Not Found');
        return;
      }

      const etag = metadata.sha256
        ? `"${metadata.sha256}"`
        : `W/"${ipaStat.size}-${Math.trunc(ipaStat.mtimeMs)}"`;

      if (req.headers['if-none-match'] === etag) {
        writeCommonHeaders(res);
        res.writeHead(304, {
          ETag: etag,
          'Cache-Control': 'public, max-age=300',
        });
        res.end();
        return;
      }

      const totalSize = ipaStat.size;
      const rangeHeader = req.headers.range;
      const commonIpaHeaders = {
        'Content-Type': 'application/octet-stream',
        'Content-Disposition': `attachment; filename="${IPA_FILENAME}"`,
        'Accept-Ranges': 'bytes',
        ETag: etag,
        'Cache-Control': 'public, max-age=300',
      };

      if (rangeHeader) {
        const range = parseByteRange(rangeHeader, totalSize);
        if (range?.invalid || range?.unsatisfiable) {
          writeCommonHeaders(res);
          res.writeHead(416, {
            'Content-Range': `bytes */${totalSize}`,
            'Content-Length': 0,
          });
          res.end();
          return;
        }
        const chunkLen = range.end - range.start + 1;
        writeCommonHeaders(res);
        res.writeHead(206, {
          ...commonIpaHeaders,
          'Content-Range': `bytes ${range.start}-${range.end}/${totalSize}`,
          'Content-Length': chunkLen,
        });
        if (method === 'HEAD') {
          res.end();
          return;
        }
        fs.createReadStream(ipaPath, {
          start: range.start,
          end: range.end,
        }).pipe(res);
        return;
      }

      writeCommonHeaders(res);
      res.writeHead(200, {
        ...commonIpaHeaders,
        'Content-Length': totalSize,
      });
      if (method === 'HEAD') {
        res.end();
        return;
      }
      fs.createReadStream(ipaPath).pipe(res);
      return;
    }

    writeCommonHeaders(res);
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
  });
}

const isEntrypoint =
  Boolean(process.argv[1]) &&
  import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href;

if (isEntrypoint) {
  const host = process.env.SIDELOAD_HOST || '127.0.0.1';
  const port = Number(process.env.SIDELOAD_PORT || 18095);
  const publicOrigin =
    process.env.SIDELOAD_PUBLIC_ORIGIN || 'https://ytm.hisameria.com';
  const dataDir = process.env.SIDELOAD_DATA_DIR || '/home/ria/www/ytm-sideload';

  const server = createSideloadServer({ dataDir, publicOrigin });
  server.listen(port, host, () => {
    console.log(
      `[sideload_server] listening on http://${host}:${port} (origin=${publicOrigin}, dir=${dataDir})`,
    );
  });
}
