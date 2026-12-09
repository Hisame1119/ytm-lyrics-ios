package io.github.hisame1119.ytm_lyrics_ios

import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(
      flutterEngine.dartExecutor.binaryMessenger,
      "ytm_lyrics_ios/wkwebview_cookies",
    ).setMethodCallHandler { call, result ->
      if (call.method == "getYouTubeCookies") {
        result.success(readYouTubeCookies())
      } else {
        result.notImplemented()
      }
    }
  }

  private fun readYouTubeCookies(): String {
    val cookieManager = CookieManager.getInstance()
    cookieManager.flush()

    val orderedMap = linkedMapOf<String, String>()
    for (url in listOf(
      "https://music.youtube.com",
      "https://www.youtube.com",
      "https://youtube.com",
    )) {
      parseCookieString(cookieManager.getCookie(url), orderedMap)
    }

    val hasYtSapisid =
      orderedMap.containsKey("SAPISID") ||
        orderedMap.containsKey("__Secure-3PAPISID") ||
        orderedMap.containsKey("__Secure-1PAPISID")
    if (!hasYtSapisid) {
      return ""
    }

    for (url in listOf(
      "https://accounts.google.com",
      "https://google.com",
    )) {
      parseCookieString(cookieManager.getCookie(url), orderedMap)
    }

    return orderedMap.entries.joinToString("; ") { "${it.key}=${it.value}" }
  }

  private fun parseCookieString(
    raw: String?,
    target: MutableMap<String, String>,
  ) {
    if (raw.isNullOrBlank()) return
    for (part in raw.split(";")) {
      val trimmed = part.trim()
      val eqIndex = trimmed.indexOf('=')
      if (eqIndex <= 0) continue
      val name = trimmed.substring(0, eqIndex).trim()
      val value = trimmed.substring(eqIndex + 1).trim()
      if (name.isEmpty() || value.isEmpty()) continue
      target.putIfAbsent(name, value)
    }
  }
}
