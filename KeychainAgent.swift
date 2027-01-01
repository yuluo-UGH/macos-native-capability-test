import Foundation
import Security

func emit(_ value: [String: Any], status: Int32 = 0) -> Never {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data([0x0a]))
    exit(status)
}

let input: Data
do {
    guard let bytes = try FileHandle.standardInput.readToEnd() else {
        emit(["ok": false, "error": "EMPTY_REQUEST"], status: 2)
    }
    input = bytes
} catch {
    emit(["ok": false, "error": "INPUT_READ_FAILED"], status: 2)
}

guard let request = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
      let operation = request["op"] as? String,
      let account = request["account"] as? String,
      account.hasPrefix("com.example.native-capability-test.") else {
    emit(["ok": false, "error": "INVALID_TEST_REQUEST"], status: 2)
}

let identity: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                               kSecAttrService as String: "Synthetic-Native-Capability-Test",
                               kSecAttrAccount as String: account,
                               kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
switch operation {
case "set":
    guard let value = request["value_b64"] as? String,
          let bytes = Data(base64Encoded: value) else {
        emit(["ok": false, "error": "INVALID_VALUE"], status: 2)
    }
    let changes: [String: Any] = [kSecValueData as String: bytes]
    let update = SecItemUpdate(identity as CFDictionary, changes as CFDictionary)
    if update == errSecItemNotFound {
        var add = identity
        add[kSecValueData as String] = bytes
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { emit(["ok": false, "status": Int(status)], status: 3) }
    } else if update != errSecSuccess {
        emit(["ok": false, "status": Int(update)], status: 3)
    }
    emit(["ok": true])
case "get":
    var query = identity
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { emit(["ok": true, "found": false]) }
    guard status == errSecSuccess, let value = result as? Data else {
        emit(["ok": false, "status": Int(status)], status: 3)
    }
    emit(["ok": true, "found": true, "value_b64": value.base64EncodedString()])
case "delete":
    let status = SecItemDelete(identity as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
        emit(["ok": false, "status": Int(status)], status: 3)
    }
    emit(["ok": true])
default:
    emit(["ok": false, "error": "UNSUPPORTED_OPERATION"], status: 2)
}
