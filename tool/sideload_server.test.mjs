import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import {
  buildAltStoreSource,
  createSideloadServer,
} from './sideload_server.mjs';

function makeTempFixtureDir() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ytm-sideload-test-'));
  const ipaBytes = Buffer.from('PK\x03\x04MOCK-IPA-PAYLOAD-0123456789abcdef');
  const iconBytes = Buffer.from([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
  ]);
  const metadata = {
    name: 'YTM Lyrics',
    bundleIdentifier: 'io.github.hisame1119.ytmLyricsIos',
    version: '1.0.0',
    buildVersion: '42',
    minOSVersion: '16.0',
    sha256: 'deadbeef1234567890abcdef',
    updatedAt: '2026-12-09T13:30:00.000Z',
    headSha: '267778b2d984cebe792b040998ed5623f6676edb',
    runNumber: '42',
    commitTitle: 'Fix iPhone lyrics bottom gap and polish screen transitions',
  };

  fs.writeFileSync(path.join(dir, 'ytm-lyrics-ios.ipa'), ipaBytes);
  fs.writeFileSync(path.join(dir, 'icon.png'), iconBytes);
  fs.writeFileSync(
    path.join(dir, 'metadata.json'),
    JSON.stringify(metadata, null, 2),
  );
  fs.writeFileSync(path.join(dir, 'secret.txt'), 'must-never-be-served');

  return { dir, ipaBytes, iconBytes, metadata };
}

test('buildAltStoreSource outputs valid AltStore/SideStore metadata with cache-busted URL', () => {
  const payload = buildAltStoreSource({
    publicOrigin: 'https://ytm.hisameria.com/',
    metadata: {
      version: '1.2.0',
      buildVersion: '88',
      minOSVersion: '16.0',
      updatedAt: '2026-12-09T13:00:00Z',
      commitTitle: 'Update release',
      headSha: 'abcdef1234567',
    },
    ipaStat: { size: 9876543, mtime: new Date('2026-12-09T13:00:00Z') },
  });

  assert.equal(payload.name, 'YTM Lyrics');
  assert.equal(payload.iconURL, 'https://ytm.hisameria.com/icon.png');
  assert.equal(payload.apps.length, 1);

  const app = payload.apps[0];
  assert.equal(app.bundleIdentifier, 'io.github.hisame1119.ytmLyricsIos');
  assert.equal(app.version, '1.2.0');
  assert.equal(app.buildVersion, '88');
  assert.equal(app.size, 9876543);
  assert.equal(
    app.downloadURL,
    'https://ytm.hisameria.com/ytm-lyrics-ios.ipa?b=88',
  );
  assert.equal(app.versions.length, 1);
  assert.equal(app.versions[0].downloadURL, app.downloadURL);
});

test('createSideloadServer serves landing page, source JSON, IPA ranges, icon, healthz, and rejects traversal', async (t) => {
  const fixture = makeTempFixtureDir();
  const server = createSideloadServer({
    dataDir: fixture.dir,
    publicOrigin: 'https://ytm.hisameria.com',
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(fixture.dir, { recursive: true, force: true });
  });

  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;

  // GET /
  const homeRes = await fetch(`${baseUrl}/`);
  assert.equal(homeRes.status, 200);
  assert.match(homeRes.headers.get('content-type') || '', /text\/html/);
  const html = await homeRes.text();
  assert.ok(
    html.includes(
      'sidestore://source?url=https%3A%2F%2Fytm.hisameria.com%2Fsource.json',
    ),
  );
  assert.ok(
    html.includes(
      'altstore://source?url=https%3A%2F%2Fytm.hisameria.com%2Fsource.json',
    ),
  );
  assert.ok(html.includes('/ytm-lyrics-ios.ipa?b=42'));

  // GET /source.json & /apps.json
  for (const sourcePath of ['/source.json', '/apps.json']) {
    const srcRes = await fetch(`${baseUrl}${sourcePath}`);
    assert.equal(srcRes.status, 200);
    assert.equal(srcRes.headers.get('access-control-allow-origin'), '*');
    const json = await srcRes.json();
    assert.equal(
      json.apps[0].bundleIdentifier,
      'io.github.hisame1119.ytmLyricsIos',
    );
    assert.equal(json.apps[0].buildVersion, '42');
    assert.equal(json.apps[0].size, fixture.ipaBytes.length);
  }

  // HEAD /ytm-lyrics-ios.ipa?b=42
  const headRes = await fetch(`${baseUrl}/ytm-lyrics-ios.ipa?b=42`, {
    method: 'HEAD',
  });
  assert.equal(headRes.status, 200);
  assert.equal(headRes.headers.get('accept-ranges'), 'bytes');
  assert.equal(
    Number(headRes.headers.get('content-length')),
    fixture.ipaBytes.length,
  );
  const etag = headRes.headers.get('etag');
  assert.equal(etag, `"${fixture.metadata.sha256}"`);

  // GET full IPA & 304 ETag
  const fullRes = await fetch(`${baseUrl}/ytm-lyrics-ios.ipa?b=42`);
  assert.equal(fullRes.status, 200);
  const downloaded = Buffer.from(await fullRes.arrayBuffer());
  assert.deepEqual(downloaded, fixture.ipaBytes);

  const notModRes = await fetch(`${baseUrl}/ytm-lyrics-ios.ipa`, {
    headers: { 'If-None-Match': etag },
  });
  assert.equal(notModRes.status, 304);

  // Range request (bytes=0-7)
  const rangeRes = await fetch(`${baseUrl}/ytm-lyrics-ios.ipa`, {
    headers: { Range: 'bytes=0-7' },
  });
  assert.equal(rangeRes.status, 206);
  assert.equal(
    rangeRes.headers.get('content-range'),
    `bytes 0-7/${fixture.ipaBytes.length}`,
  );
  const rangeBuf = Buffer.from(await rangeRes.arrayBuffer());
  assert.deepEqual(rangeBuf, fixture.ipaBytes.subarray(0, 8));

  // Icon & healthz
  const iconRes = await fetch(`${baseUrl}/icon.png`);
  assert.equal(iconRes.status, 200);
  assert.equal(iconRes.headers.get('content-type'), 'image/png');
  assert.deepEqual(Buffer.from(await iconRes.arrayBuffer()), fixture.iconBytes);

  const healthRes = await fetch(`${baseUrl}/healthz`);
  assert.equal(healthRes.status, 200);
  const health = await healthRes.json();
  assert.equal(health.ok, true);
  assert.equal(health.buildVersion, '42');

  // Whitelist rejections
  for (const badPath of ['/secret.txt', '/../secret.txt', '/unknown']) {
    const badRes = await fetch(`${baseUrl}${badPath}`);
    assert.equal(badRes.status, 404);
  }
});
