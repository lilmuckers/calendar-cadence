import Foundation

/// Where a `mailto:` link in a meeting's notes or attachments goes: the webmail of the meeting's
/// calendar account (Gmail for Google, Outlook on the web for Microsoft 365), else the Mail app.
public enum MailLink {
    public enum Webmail: Equatable, Sendable { case gmail, outlook }

    public static func webmail(for kind: CalendarKind) -> Webmail? {
        switch kind {
        case .google, .googleViaMac: .gmail
        case .microsoft: .outlook
        default: nil
        }
    }

    /// The first email address in an account title like "me@example.com" or "Work (me@example.com)".
    public static func accountEmail(_ title: String) -> String? {
        title.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == ")" || $0 == "<" || $0 == ">" })
            .map(String.init).first { $0.contains("@") && !$0.hasPrefix("@") && !$0.hasSuffix("@") }
    }

    /// A compose page for `mailto`, with its recipients, subject, body, cc and bcc. `account` picks the
    /// signed-in Google account (Gmail's `authuser`). Nil when `mailto` isn't a mailto link.
    public static func composeURL(_ mailto: URL, webmail: Webmail, account: String? = nil) -> URL? {
        guard mailto.scheme?.lowercased() == "mailto",
              let parts = URLComponents(url: mailto, resolvingAgainstBaseURL: false) else { return nil }
        let to = parts.path
        var fields: [String: String] = [:]
        for item in parts.queryItems ?? [] {
            guard let value = item.value, !value.isEmpty else { continue }
            let key = item.name.lowercased()
            if key == "to" { fields["to"] = [to, value].filter { !$0.isEmpty }.joined(separator: ",") } else { fields[key] = value }
        }
        if fields["to"] == nil, !to.isEmpty { fields["to"] = to }
        var out = URLComponents()
        out.scheme = "https"
        var items: [URLQueryItem] = []
        switch webmail {
        case .gmail:
            out.host = "mail.google.com"
            out.path = "/mail/"
            if let account { items.append(URLQueryItem(name: "authuser", value: account)) }
            items += [URLQueryItem(name: "view", value: "cm"), URLQueryItem(name: "fs", value: "1")]
            let names = [("to", "to"), ("cc", "cc"), ("bcc", "bcc"), ("subject", "su"), ("body", "body")]
            items += names.compactMap { key, name in fields[key].map { URLQueryItem(name: name, value: $0) } }
        case .outlook:
            out.host = "outlook.office.com"
            out.path = "/mail/deeplink/compose"
            let names = ["to", "cc", "bcc", "subject", "body"]
            items += names.compactMap { key in fields[key].map { URLQueryItem(name: key, value: $0) } }
        }
        out.queryItems = items
        return out.url
    }
}
