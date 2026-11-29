import Foundation

/// What a link in rendered markdown points at, so people and files can be told apart from web pages.
public enum LinkKind: Equatable, Sendable {
    /// An @-mention or email address (`mailto:`).
    case person
    /// A document: a local file, a file by its extension, or a cloud document or drive.
    case file
    case web

    static let fileExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "key", "pages", "numbers", "csv", "txt", "md", "rtf",
        "odt", "ods", "odp", "zip", "png", "jpg", "jpeg", "gif", "heic", "mov", "mp4", "fig", "sketch",
    ]
    static let fileHosts = ["docs.google.com", "drive.google.com", "sharepoint.com", "onedrive.live.com", "1drv.ms",
                            "dropbox.com", "box.com", "icloud.com"]

    public init(_ url: URL) {
        let scheme = url.scheme?.lowercased()
        if scheme == "mailto" { self = .person; return }
        if scheme == "file" { self = .file; return }
        if Self.fileExtensions.contains(url.pathExtension.lowercased()) { self = .file; return }
        let host = url.host?.lowercased() ?? ""
        if Self.fileHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { self = .file; return }
        self = .web
    }
}
