import Foundation
import Security

public enum ChannelError: LocalizedError {
    case keychainWriteFailed
    case badURL
    case telegramRejected
    case noTelegramChat
    case invalidRecipient
    case mailScriptFailed(String)

    public var errorDescription: String? {
        switch self {
        case .keychainWriteFailed: return "텔레그램 토큰을 Keychain에 저장하지 못했습니다."
        case .badURL:              return "텔레그램 주소를 만들지 못했습니다."
        case .telegramRejected:    return "텔레그램이 연결을 거부했습니다. 토큰을 다시 확인하세요."
        case .noTelegramChat:      return "봇 채팅을 찾지 못했습니다. 텔레그램에서 봇에게 /start를 보낸 뒤 다시 연결하세요."
        case .invalidRecipient:    return "받는 이메일 주소를 확인하세요."
        case .mailScriptFailed(let detail): return "Mail 발송 실패: \(detail)"
        }
    }
}

// MARK: - Telegram

/// Bot token lives in the Keychain only. Never in UserDefaults, source, or logs.
public enum TelegramSettingsStore {
    private static let service = "com.jkun.token-usage-widget.telegram"
    private static let account = "bot-token"

    public static func token() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func save(token: String) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var query = base
        query[kSecValueData as String] = Data(token.utf8)
        // Explicit rather than inherited: readable only while the Mac is
        // unlocked, and never synced to iCloud Keychain.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        query[kSecAttrSynchronizable as String] = false
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
            throw ChannelError.keychainWriteFailed
        }
    }

    public static func clear() {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
    }
}

public enum TelegramBot {
    private static func call(token: String, method: String,
                            payload: [String: Any] = [:]) async throws -> [String: Any] {
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/\(method)") else {
            throw ChannelError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["ok"] as? Bool) == true else {
            throw ChannelError.telegramRejected
        }
        return json
    }

    public static func connect(token: String) async throws -> (botName: String, chatID: String) {
        let me = try await call(token: token, method: "getMe")
        let botName = ((me["result"] as? [String: Any])?["username"] as? String) ?? "봇"
        let updates = try await call(token: token, method: "getUpdates")
        let result = updates["result"] as? [[String: Any]] ?? []
        for update in result.reversed() {
            guard let message = update["message"] as? [String: Any],
                  let chat = message["chat"] as? [String: Any],
                  let id = chat["id"] as? NSNumber else { continue }
            return (botName, id.stringValue)
        }
        throw ChannelError.noTelegramChat
    }

    public static func send(token: String, chatID: String, text: String) async throws {
        _ = try await call(token: token, method: "sendMessage",
                           payload: ["chat_id": chatID, "text": text])
    }
}

// MARK: - Mail

/// Sends through the account already configured in macOS Mail.
///
/// Two things changed here. The script no longer interpolates values into
/// AppleScript source — recipient, subject and body arrive as `argv`, so no
/// amount of quoting in a user-entered address can alter the script. And it runs
/// out of process via `osascript` on a background queue: the old version called
/// synchronous `NSAppleScript` from a `Task` that inherited `@MainActor`, which
/// froze the whole UI for as long as Mail took to wake up.
public enum MailSender {
    private static let script = """
    on run argv
        set theRecipient to item 1 of argv
        set theSubject to item 2 of argv
        set theBody to item 3 of argv
        tell application "Mail"
            set outgoingMessage to make new outgoing message with properties {subject:theSubject, content:theBody, visible:false}
            tell outgoingMessage
                make new to recipient at end of to recipients with properties {address:theRecipient}
                send
            end tell
        end tell
    end run
    """

    public static func send(to recipient: String, subject: String, body: String) async throws {
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPlausibleEmail(trimmed) else { throw ChannelError.invalidRecipient }

        let result: ProcessRunner.Result? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: ProcessRunner.run(
                    URL(fileURLWithPath: "/usr/bin/osascript"),
                    arguments: ["-", trimmed, subject, body],
                    input: Data(script.utf8),
                    timeout: 60
                ))
            }
        }

        guard let result else { throw ChannelError.mailScriptFailed("osascript를 실행할 수 없습니다.") }
        if result.timedOut { throw ChannelError.mailScriptFailed("시간 초과") }
        guard result.status == 0 else {
            let detail = result.errorText.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ChannelError.mailScriptFailed(detail.isEmpty ? "종료 코드 \(result.status)" : detail)
        }
    }
}
