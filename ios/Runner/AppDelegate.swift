import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let cookieChannel = FlutterMethodChannel(
      name: "ytm_lyrics_ios/wkwebview_cookies",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    cookieChannel.setMethodCallHandler { call, result in
      if call.method == "getYouTubeCookies" {
        DispatchQueue.main.async {
          WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            var ytMap: [String: String] = [:]
            var googleMap: [String: String] = [:]
            for cookie in cookies {
              let domain = cookie.domain.lowercased()
              if domain == "youtube.com" || domain.hasSuffix(".youtube.com") {
                if domain == "music.youtube.com" || ytMap[cookie.name] == nil {
                  ytMap[cookie.name] = cookie.value
                }
              } else if domain == "google.com" || domain.hasSuffix(".google.com") {
                if googleMap[cookie.name] == nil {
                  googleMap[cookie.name] = cookie.value
                }
              }
            }
            let ytAuthKeys = ["SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID"]
            let hasYouTubeAuthCookie = ytAuthKeys.contains {
              guard let val = ytMap[$0] else { return false }
              return !val.isEmpty
            }
            guard hasYouTubeAuthCookie else {
              result("")
              return
            }
            var merged = googleMap
            for (k, v) in ytMap {
              merged[k] = v
            }
            let header = merged.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            result(header)
          }
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
