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
            var map: [String: String] = [:]
            for cookie in cookies {
              let domain = cookie.domain.lowercased()
              if domain.contains("youtube.com") || domain.contains("google.com") {
                if domain.contains("youtube.com") || map[cookie.name] == nil {
                  map[cookie.name] = cookie.value
                }
              }
            }
            let header = map.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            result(header)
          }
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
