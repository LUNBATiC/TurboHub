import Foundation
import SharedCore

/// Cloud providers offered in the TV settings screen and the phone pairing page.
/// Endpoints mirror the mobile app's 网盘账号中心 so both clients share the same CatPaw API.
enum TVCloudProvider: String, CaseIterable, Identifiable {
    case quark
    case uc
    case baidu
    case pan115
    case pan189
    case guangya
    case pan123

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quark: return "夸克网盘"
        case .uc: return "UC 网盘"
        case .baidu: return "百度网盘"
        case .pan115: return "115 网盘"
        case .pan189: return "天翼云盘"
        case .guangya: return "光鸭云盘"
        case .pan123: return "123 云盘"
        }
    }

    var symbol: String {
        switch self {
        case .quark: return "cloud.fill"
        case .uc: return "cloud"
        case .baidu: return "externaldrive.fill"
        case .pan115: return "archivebox.fill"
        case .pan189: return "cloud.sun.fill"
        case .guangya: return "bird.fill"
        case .pan123: return "square.stack.3d.up.fill"
        }
    }

    var hint: String {
        switch self {
        case .quark: return "支持 App 扫码登录，或手动粘贴网页 Cookie"
        case .uc: return "支持扫码登录，也可手动填写 Cookie / Token"
        case .baidu: return "支持百度 App 扫码登录，或手动粘贴 Cookie"
        case .pan115: return "支持 115 App 扫码登录，或手动粘贴 Cookie"
        case .pan189: return "支持天翼云盘 App 扫码登录，或手动粘贴 Cookie"
        case .guangya: return "支持扫码登录，或粘贴光鸭 Token"
        case .pan123: return "使用 123 网盘账号与密码登录"
        }
    }

    var qrProvider: String? {
        switch self {
        case .quark: return "quark"
        case .uc: return "ucCookie"
        case .baidu: return "baidu"
        case .pan115: return "pan115"
        case .pan189: return "pan189"
        case .guangya: return "guangya"
        case .pan123: return nil
        }
    }

    var manualButtonTitle: String {
        self == .pan123 ? "账号密码" : (self == .guangya ? "填写 Token" : "Cookie 登录")
    }

    var primaryFieldTitle: String {
        switch self {
        case .pan123: return "账号"
        case .uc: return "Cookie"
        case .guangya: return "Token JSON"
        default: return "Cookie"
        }
    }

    var secondaryFieldTitle: String { self == .pan123 ? "密码" : "Token" }

    var usesSecondaryField: Bool { self == .pan123 || self == .uc }

    var isAccountForm: Bool { self == .pan123 }

    var manualDescription: String {
        switch self {
        case .quark: return "在浏览器登录夸克网页版后，从开发者工具或 Cookie 导出工具复制完整 Cookie（包含 __pus 等字段）。"
        case .uc: return "填写 UC 网页版 Cookie；如需 Token 可一并填写，至少填写其中一项。推荐直接使用扫码登录。"
        case .baidu: return "在浏览器登录百度网盘后复制完整 Cookie（包含 BDUSS、STOKEN 等字段）。"
        case .pan115: return "从浏览器或抓包工具复制 115 Cookie（通常包含 UID、CID、SEID、KID 字段）。"
        case .pan189: return "在浏览器登录天翼云盘后复制完整 Cookie。"
        case .guangya: return "粘贴光鸭云盘的 Token JSON（以 { 开头、以 } 结尾）。"
        case .pan123: return "输入 123 云盘账号和密码，TurboHub 会调用源脚本登录并保存令牌。"
        }
    }

    var clearPaths: [String] {
        switch self {
        case .quark: return ["/website/api/credential/quark/cookie"]
        case .uc: return ["/website/api/uc"]
        case .baidu: return ["/website/api/credential/baidu/cookie"]
        case .pan115: return ["/website/api/pan115/cookie"]
        case .pan189: return ["/website/api/pan189/cookie", "/website/api/pan189/account"]
        case .guangya: return ["/website/api/guangya/token"]
        case .pan123: return ["/website/api/pan123/account"]
        }
    }

    func isConfigured(in data: JSONValue) -> Bool {
        func nonEmpty(_ value: JSONValue?) -> Bool {
            guard let text = value?.text ?? value?.string else { return false }
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        switch self {
        case .quark: return nonEmpty(data["quark"]?["cookie"])
        case .uc: return nonEmpty(data["uc"]?["cookie"]) || nonEmpty(data["uc"]?["token"])
        case .baidu: return nonEmpty(data["baidu"]?["cookie"])
        case .pan115: return nonEmpty(data["pan115"]?["cookie"])
        case .pan189: return nonEmpty(data["pan189"]?["cookie"]) || nonEmpty(data["pan189"]?["account"])
        case .guangya: return nonEmpty(data["guangya"]?["token"])
        case .pan123: return nonEmpty(data["pan123"]?["account"]) && nonEmpty(data["pan123"]?["password"])
        }
    }

    /// Mirrors CloudManualLoginSheet's save logic; returns a user-readable error on invalid input.
    func manualRequest(primary: String, secondary: String) -> (path: String, values: [String: String])? {
        switch self {
        case .quark:
            return ("/website/api/quark/cookie", ["value": primary])
        case .baidu:
            return ("/website/api/credential/baidu/cookie", ["value": primary])
        case .pan115:
            return ("/website/api/pan115/cookie", ["value": primary])
        case .pan189:
            return ("/website/api/pan189/cookie", ["value": primary])
        case .guangya:
            return ("/website/api/guangya/token", ["value": primary])
        case .pan123:
            return ("/website/api/pan123/account", ["account": primary, "password": secondary])
        case .uc:
            if !primary.isEmpty { return ("/website/api/credential/uc/cookie", ["value": primary]) }
            return ("/website/api/credential/uc/token", ["value": secondary])
        }
    }

    /// Saving UC can require two separate values; return all requests in order.
    func manualRequests(primary: String, secondary: String) -> [(path: String, values: [String: String])] {
        if self == .uc {
            var result: [(String, [String: String])] = []
            if !primary.isEmpty { result.append(("/website/api/credential/uc/cookie", ["value": primary])) }
            if !secondary.isEmpty { result.append(("/website/api/credential/uc/token", ["value": secondary])) }
            return result
        }
        guard let request = manualRequest(primary: primary, secondary: secondary) else { return [] }
        return [request]
    }
}
