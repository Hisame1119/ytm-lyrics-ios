import assert from 'node:assert/strict';
import test from 'node:test';

import {
  buildCookieHeaderFromCdpCookies,
  buildSapisidAuthHeader,
  extractSapisidFromCookie,
  parseAccountMenuProfile,
} from './server_auth.mjs';

test('extractSapisidFromCookie extracts SAPISID and normalizes Cookie prefix/JSON escaping', () => {
  const plain = extractSapisidFromCookie('SID=s1; SAPISID=sap_123; HSID=h1');
  assert.deepEqual(plain, {
    rawCookie: 'SID=s1; SAPISID=sap_123; HSID=h1',
    sapisid: 'sap_123',
  });

  const escaped = extractSapisidFromCookie(
    '"Cookie: PREF=f4; __Secure-3PAPISID=sec_3p_456\\nSID=s2"',
  );
  assert.ok(escaped);
  assert.equal(escaped.sapisid, 'sec_3p_456');
  assert.equal(escaped.rawCookie.startsWith('Cookie:'), false);
  assert.match(escaped.rawCookie, /SID=s2/);

  assert.equal(extractSapisidFromCookie('SID=s1; PREF=f4'), null);
  assert.equal(extractSapisidFromCookie(''), null);
});

test('buildSapisidAuthHeader produces deterministic SAPISIDHASH format', () => {
  const nowMs = 1700000000 * 1000;
  const header = buildSapisidAuthHeader(
    'test_sid_123',
    'https://music.youtube.com',
    nowMs,
  );
  assert.match(header, /^SAPISIDHASH 1700000000_[0-9a-f]{40}$/);
  assert.equal(
    buildSapisidAuthHeader('test_sid_123', 'https://music.youtube.com', nowMs),
    header,
  );
});

test('buildCookieHeaderFromCdpCookies prioritizes music.youtube.com, filters domains, and requires SID', () => {
  const missingSid = buildCookieHeaderFromCdpCookies([
    { name: 'SAPISID', value: 'only_sapisid', domain: '.youtube.com' },
  ]);
  assert.equal(missingSid, null);

  const built = buildCookieHeaderFromCdpCookies([
    { name: 'SECRET', value: 'ignore_me', domain: '.example.com' },
    { name: 'SAPISID', value: 'root_val', domain: '.youtube.com' },
    { name: 'SAPISID', value: 'music_val', domain: 'music.youtube.com' },
    { name: '__Secure-3PSID', value: 'sid_3p', domain: '.youtube.com' },
    { name: 'LOGIN_INFO', value: 'login_ok', domain: '.youtube.com' },
  ]);

  assert.ok(built);
  assert.equal(built.sapisid, 'music_val');
  assert.match(built.rawCookie, /SAPISID=music_val/);
  assert.match(built.rawCookie, /__Secure-3PSID=sid_3p/);
  assert.doesNotMatch(built.rawCookie, /ignore_me/);
});

test('parseAccountMenuProfile extracts account name, handle, and avatar URL', () => {
  const profile = parseAccountMenuProfile({
    actions: [
      {
        openPopupAction: {
          popup: {
            multiPageMenuRenderer: {
              header: {
                activeAccountHeaderRenderer: {
                  accountName: { runs: [{ text: 'YTM Tester' }] },
                  channelHandle: { simpleText: '@ytmtester' },
                  accountPhoto: {
                    thumbnails: [
                      { url: 'https://yt3.ggpht.com/small.jpg' },
                      { url: 'https://yt3.ggpht.com/large.jpg' },
                    ],
                  },
                },
              },
            },
          },
        },
      },
    ],
  });

  assert.deepEqual(profile, {
    accountName: 'YTM Tester',
    accountHandle: '@ytmtester',
    avatarUrl: 'https://yt3.ggpht.com/large.jpg',
  });
  assert.equal(parseAccountMenuProfile({ actions: [] }), null);
});
