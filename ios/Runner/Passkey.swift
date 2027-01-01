import CryptoKit
import Flutter
import Foundation
import LocalAuthentication
import Security

/// Unlocks an identity with Face ID, Touch ID or the device passcode.
///
/// The passphrase is sealed to a P-256 key made inside the Secure Enclave.
/// The key never leaves it, only opens anything once the person proves it
/// is them, stays on this device only and is erased if the passcode is
/// turned off, so the sealed passphrase is worthless anywhere else.
final class Passkey {
  static let algorithm = SecKeyAlgorithm.eciesEncryptionCofactorVariableIVX963SHA256AESGCM

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    let alias = arguments["alias"] as? String ?? ""
    let reason = arguments["reason"] as? String ?? "Unlock Zephyron"
    switch call.method {
    case "support":
      result(support())
    case "seal":
      guard !alias.isEmpty, let secret = arguments["secret"] as? String else {
        result(FlutterError(code: "failed", message: "Nothing to seal", details: nil))
        return
      }
      seal(alias, secret: secret, reason: reason, result: result)
    case "unseal":
      guard !alias.isEmpty, let sealed = (arguments["sealed"] as? FlutterStandardTypedData)?.data
      else {
        result(FlutterError(code: "missing", message: "Nothing to open", details: nil))
        return
      }
      unseal(alias, sealed: sealed, reason: reason, result: result)
    case "forget":
      if !alias.isEmpty { SecItemDelete(query(alias) as CFDictionary) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Whether a passkey can be made: "ready", "unset" with no passcode, or "unsupported".
  func support() -> String {
    guard SecureEnclave.isAvailable else { return "unsupported" }
    var error: NSError?
    if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return "ready" }
    return error?.code == LAError.passcodeNotSet.rawValue ? "unset" : "unsupported"
  }

  func query(_ alias: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassKey,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrApplicationTag as String: Data(alias.utf8),
    ]
  }

  static func cancelled(_ error: Error?) -> Bool {
    guard let code = (error as NSError?)?.code else { return false }
    return [
      Int(errSecUserCanceled), LAError.userCancel.rawValue, LAError.systemCancel.rawValue,
      LAError.appCancel.rawValue,
    ].contains(code)
  }

  static func fail(_ error: Error?) -> FlutterError {
    FlutterError(code: "failed", message: error?.localizedDescription, details: nil)
  }

  func seal(_ alias: String, secret: String, reason: String, result: @escaping FlutterResult) {
    // Proves it is the person before a passkey is made, as unlocking will.
    LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) {
      allowed, error in
      guard allowed else {
        DispatchQueue.main.async { result(Passkey.cancelled(error) ? nil : Passkey.fail(error)) }
        return
      }
      // A new passkey always gets a new key.
      SecItemDelete(self.query(alias) as CFDictionary)
      var failure: Unmanaged<CFError>?
      guard
        let access = SecAccessControlCreateWithFlags(
          kCFAllocatorDefault,
          kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
          [.privateKeyUsage, .userPresence],
          &failure
        ),
        let key = SecKeyCreateRandomKey(
          [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs as String: [
              kSecAttrIsPermanent as String: true,
              kSecAttrApplicationTag as String: Data(alias.utf8),
              kSecAttrAccessControl as String: access,
            ],
          ] as CFDictionary,
          &failure
        ),
        let open = SecKeyCopyPublicKey(key),
        SecKeyIsAlgorithmSupported(open, .encrypt, Passkey.algorithm),
        let sealed = SecKeyCreateEncryptedData(
          open, Passkey.algorithm, Data(secret.utf8) as CFData, &failure) as Data?
      else {
        let error = failure?.takeRetainedValue()
        SecItemDelete(self.query(alias) as CFDictionary)
        DispatchQueue.main.async { result(Passkey.fail(error)) }
        return
      }
      DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: sealed)) }
    }
  }

  func unseal(_ alias: String, sealed: Data, reason: String, result: @escaping FlutterResult) {
    // Opening the key shows Face ID, Touch ID or the passcode, and waits.
    DispatchQueue.global(qos: .userInitiated).async {
      let context = LAContext()
      context.localizedReason = reason
      var search = self.query(alias)
      search[kSecAttrKeyClass as String] = kSecAttrKeyClassPrivate
      search[kSecReturnRef as String] = true
      search[kSecUseAuthenticationContext as String] = context
      var item: CFTypeRef?
      guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let found = item
      else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "missing", message: "This phone no longer holds the passkey", details: nil))
        }
        return
      }
      var failure: Unmanaged<CFError>?
      // A key search that succeeds always returns a SecKey.
      let key = found as! SecKey
      guard
        let opened = SecKeyCreateDecryptedData(key, Passkey.algorithm, sealed as CFData, &failure)
          as Data?
      else {
        let error = failure?.takeRetainedValue()
        DispatchQueue.main.async { result(Passkey.cancelled(error) ? nil : Passkey.fail(error)) }
        return
      }
      DispatchQueue.main.async { result(String(data: opened, encoding: .utf8)) }
    }
  }
}
