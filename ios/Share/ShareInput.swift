import Foundation

/// What another app handed to the share sheet: a link, some text, or both.
enum ShareInput {
    static func read(_ context: NSExtensionContext?) async -> (text: String?, link: String?) {
        var text: String?, link: String?
        let items = (context?.inputItems as? [NSExtensionItem]) ?? []
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            if link == nil, provider.canLoadObject(ofClass: URL.self) {
                link = await withCheckedContinuation { (found: CheckedContinuation<String?, Never>) in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in found.resume(returning: url?.absoluteString) }
                }
            } else if text == nil, provider.canLoadObject(ofClass: String.self) {
                text = await withCheckedContinuation { (found: CheckedContinuation<String?, Never>) in
                    _ = provider.loadObject(ofClass: String.self) { string, _ in found.resume(returning: string) }
                }
            }
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false ? trimmed : nil, link)
    }
}
