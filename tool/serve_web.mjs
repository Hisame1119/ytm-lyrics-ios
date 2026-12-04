import http from 'node:http';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const DEFAULT_WEB_ROOT = path.resolve(__dirname, '..', 'build', 'web');

const webRoot = path.resolve(process.env.WEB_ROOT || DEFAULT_WEB_ROOT);
const host = process.env.HOST || '127.0.0.1';
const port = Number(process.env.PORT || 8765);

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff2': 'font/woff2',
  '.frag': 'application/octet-stream',
  '.opus': 'audio/ogg; codecs=opus',
  '.ogg': 'audio/ogg',
  '.m4a': 'audio/mp4',
  '.mp4': 'audio/mp4',
  '.mp3': 'audio/mpeg',
  '.wav': 'audio/wav',
  '.flac': 'audio/flac',
  '.ttml': 'application/xml; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
  '.lrc': 'text/plain; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
};

const NO_CACHE_BASENAMES = new Set([
  'index.html',
  'manifest.json',
  'flutter_bootstrap.js',
  'flutter_service_worker.js',
  'version.json',
]);

const NO_CACHE_EXTENSIONS = new Set([
  '.html',
  '.json',
  '.js',
  '.mjs',
  '.wasm',
  '.frag',
  '.css',
]);

function getMimeType(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  return MIME_TYPES[ext] || 'application/octet-stream';
}

function getCacheControl(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  const base = path.basename(filePath).toLowerCase();
  if (NO_CACHE_EXTENSIONS.has(ext) || NO_CACHE_BASENAMES.has(base)) {
    return 'no-store, no-cache, must-revalidate';
  }
  return 'public, max-age=3600';
}

function resolveSafePath(pathname) {
  let decoded;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    return { status: 400 };
  }

  const normalizedRel = decoded === '/' ? 'index.html' : decoded.replace(/^\/+/, '');
  const resolved = path.resolve(webRoot, normalizedRel);
  const insideRoot =
    resolved === webRoot || resolved.startsWith(webRoot + path.sep);
  if (!insideRoot) {
    return { status: 403 };
  }
  return { status: 200, filePath: resolved };
}

function parseByteRange(rangeHeader, totalSize) {
  if (!rangeHeader || !rangeHeader.startsWith('bytes=')) {
    return null;
  }
  const spec = rangeHeader.slice('bytes='.length).trim();
  if (!spec || spec.includes(',')) {
    return { invalid: true };
  }
  const dashIdx = spec.indexOf('-');
  if (dashIdx === -1) {
    return { invalid: true };
  }
  const startRaw = spec.slice(0, dashIdx).trim();
  const endRaw = spec.slice(dashIdx + 1).trim();

  if (!startRaw && !endRaw) {
    return { invalid: true };
  }

  let start;
  let end;
  if (!startRaw) {
    const suffixLen = Number(endRaw);
    if (!Number.isInteger(suffixLen) || suffixLen <= 0 || totalSize <= 0) {
      return { invalid: true };
    }
    start = Math.max(0, totalSize - suffixLen);
    end = totalSize - 1;
  } else {
    start = Number(startRaw);
    end = endRaw ? Number(endRaw) : totalSize - 1;
    if (
      !Number.isInteger(start) ||
      !Number.isInteger(end) ||
      start < 0 ||
      end < start ||
      start >= totalSize
    ) {
      return { invalid: true };
    }
    end = Math.min(end, totalSize - 1);
  }

  return { invalid: false, start, end };
}

const server = http.createServer(async (req, res) => {
  const method = (req.method || 'GET').toUpperCase();
  if (method !== 'GET' && method !== 'HEAD') {
    res.writeHead(405, {
      Allow: 'GET, HEAD',
      'Content-Type': 'text/plain; charset=utf-8',
    });
    res.end('Method Not Allowed');
    return;
  }

  const parsedUrl = new URL(req.url || '/', `http://${host}`);
  const resolved = resolveSafePath(parsedUrl.pathname);
  if (resolved.status !== 200) {
    res.writeHead(resolved.status, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end(resolved.status === 403 ? 'Forbidden' : 'Bad Request');
    return;
  }

  let targetPath = resolved.filePath;
  let stat;
  try {
    stat = await fsp.stat(targetPath);
    if (stat.isDirectory()) {
      targetPath = path.join(targetPath, 'index.html');
      stat = await fsp.stat(targetPath);
    }
  } catch {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
    return;
  }

  if (!stat.isFile()) {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
    return;
  }

  const totalSize = stat.size;
  const baseHeaders = {
    'Content-Type': getMimeType(targetPath),
    'Accept-Ranges': 'bytes',
    'Cache-Control': getCacheControl(targetPath),
    'X-Content-Type-Options': 'nosniff',
  };

  const rangeResult = parseByteRange(req.headers.range, totalSize);
  if (rangeResult?.invalid) {
    res.writeHead(416, {
      ...baseHeaders,
      'Content-Range': `bytes */${totalSize}`,
    });
    res.end();
    return;
  }

  if (rangeResult) {
    const { start, end } = rangeResult;
    const chunkLen = end - start + 1;
    res.writeHead(206, {
      ...baseHeaders,
      'Content-Range': `bytes ${start}-${end}/${totalSize}`,
      'Content-Length': String(chunkLen),
    });
    if (method === 'HEAD') {
      res.end();
      return;
    }
    const stream = fs.createReadStream(targetPath, { start, end });
    stream.on('error', () => {
      if (!res.headersSent) res.writeHead(500);
      res.end();
    });
    stream.pipe(res);
    return;
  }

  res.writeHead(200, {
    ...baseHeaders,
    'Content-Length': String(totalSize),
  });
  if (method === 'HEAD') {
    res.end();
    return;
  }
  const stream = fs.createReadStream(targetPath);
  stream.on('error', () => {
    if (!res.headersSent) res.writeHead(500);
    res.end();
  });
  stream.pipe(res);
});

server.listen(port, host, () => {
  console.log(`Serving ${webRoot} on http://${host}:${port} (Accept-Ranges: bytes)`);
});
