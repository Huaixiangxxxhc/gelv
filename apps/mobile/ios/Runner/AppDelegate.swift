import Flutter
import Security
import UIKit

private enum KeychainFailure: Error {
  case status(OSStatus)
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let secureStoreChannelName = "gelv/secure_store"
  private let secureStoreService = "com.gelv.app.secure_store"
  private var secureStoreChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: secureStoreChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleSecureStoreCall(call, result: result)
    }
    secureStoreChannel = channel
  }

  private func handleSecureStoreCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    let keyId = arguments?["keyId"] as? String ?? "gelv.byok.api_key.v1"
    do {
      switch call.method {
      case "write":
        guard let value = arguments?["value"] as? String, !value.isEmpty else {
          result(FlutterError(
            code: "INVALID_ARGUMENT",
            message: "密钥不能为空",
            details: nil
          ))
          return
        }
        try writeSecret(value, keyId: keyId)
        result(nil)
      case "read":
        result(try readSecret(keyId: keyId))
      case "exists":
        result(try readSecret(keyId: keyId) != nil)
      case "delete":
        try deleteSecret(keyId: keyId)
        result(nil)
      case "backendInfo":
        result([
          "backendId": "ios_keychain",
          "displayName": "iOS Keychain",
          "platform": "ios",
          "isAvailable": true,
          "details": "kSecClassGenericPassword; ThisDeviceOnly; no iCloud sync",
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(
        code: "SECURE_STORE_ERROR",
        message: "系统安全存储操作失败，未回显任何密钥材料",
        details: nil
      ))
    }
  }

  private func baseKeychainQuery(keyId: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: secureStoreService,
      kSecAttrAccount as String: keyId,
      kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
    ]
  }

  private func readSecret(keyId: String) throws -> String? {
    var query = baseKeychainQuery(keyId: keyId)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess else {
      throw KeychainFailure.status(status)
    }
    guard let data = item as? Data else {
      throw KeychainFailure.status(errSecDecode)
    }
    return String(data: data, encoding: .utf8)
  }

  private func writeSecret(_ value: String, keyId: String) throws {
    let query = baseKeychainQuery(keyId: keyId)
    let deleteStatus = SecItemDelete(query as CFDictionary)
    if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
      throw KeychainFailure.status(deleteStatus)
    }
    var addQuery = query
    addQuery[kSecValueData as String] = Data(value.utf8)
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let status = SecItemAdd(addQuery as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw KeychainFailure.status(status)
    }
  }

  private func deleteSecret(keyId: String) throws {
    let status = SecItemDelete(baseKeychainQuery(keyId: keyId) as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound {
      throw KeychainFailure.status(status)
    }
  }
}
