import Foundation

/// A list of feeds in OPML, the file other readers export and import.
enum OPML {
    struct Item: Equatable {
        var url: String
        var title: String
        var tags: [String]
    }

    /// The feeds of an OPML file. Folders (outlines without an address) and `category` attributes become tags.
    static func parse(_ data: Data) -> [Item] {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        parser.parse()
        return reader.items
    }

    /// The feeds as an OPML 2.0 file: one outline each, with their tags as `category`.
    static func export(_ feeds: [Feed], title: String = "Kaivou feeds") -> Data {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n<head><title>\(esc(title))</title></head>\n<body>\n"
        for feed in feeds where !feed.removed {
            let name = esc(feed.name)
            out += "<outline type=\"rss\" text=\"\(name)\" title=\"\(name)\" xmlUrl=\"\(esc(feed.url))\""
            if !feed.tags.isEmpty { out += " category=\"\(esc(feed.tags.joined(separator: ",")))\"" }
            out += "/>\n"
        }
        out += "</body>\n</opml>\n"
        return Data(out.utf8)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var items: [Item] = []
        private var folders: [String?] = []   // one entry per open outline: its name when it is a folder

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            guard name.lowercased() == "outline" else { return }
            let label = (a["title"] ?? a["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let url = (a["xmlUrl"] ?? a["xmlurl"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { folders.append(label.isEmpty ? nil : label); return }
            folders.append(nil)
            var tags = (a["category"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            if tags.isEmpty { tags = folders.compactMap { $0 } }
            var seen = Set<String>()
            tags = tags.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            items.append(Item(url: url, title: label, tags: tags))
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name.lowercased() == "outline", !folders.isEmpty { folders.removeLast() }
        }
    }
}
