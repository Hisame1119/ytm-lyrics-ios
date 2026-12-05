const baseUrl = process.env.YTM_SERVER_URL || 'http://127.0.0.1:8765';

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function main() {
  let startRes;
  try {
    startRes = await fetch(`${baseUrl}/api/auth/pc-login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
    });
  } catch (err) {
    console.error(
      `ローカルサーバ (${baseUrl}) に接続できませんでした。先に serve_web.mjs を起動してください。`,
    );
    console.error(String(err?.message || err));
    process.exit(1);
  }

  const startData = await startRes.json();
  if (!startRes.ok || startData.pcLoginStatus === 'error') {
    console.error(
      'PC ブラウザログインを開始できませんでした:',
      startData.error || startData.pcLoginMessage || `HTTP ${startRes.status}`,
    );
    process.exit(1);
  }

  console.log(
    startData.pcLoginMessage ||
      'Google ログインウィンドウを開きました。ログイン完了まで待機しています...',
  );

  for (;;) {
    await sleep(1500);
    const res = await fetch(`${baseUrl}/api/auth/session`);
    const status = await res.json();
    if (!status.pcLoginRunning) {
      if (status.signedIn && status.pcLoginStatus === 'completed') {
        console.log(
          `連携完了: ${status.accountName || 'YouTube Music'} ${status.accountHandle || ''}`.trim(),
        );
        process.exit(0);
      }
      console.error(
        `ログイン未完了 (${status.pcLoginStatus}): ${status.pcLoginMessage || '中断されました'}`,
      );
      process.exit(1);
    }
  }
}

await main();
