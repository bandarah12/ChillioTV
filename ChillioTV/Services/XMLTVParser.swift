import Foundation

// MARK: - XMLTV Electronic Program Guide (EPG) Parser

final class XMLTVParser: NSObject, XMLParserDelegate {
    private var programsByChannel: [String: [EPGProgram]] = [:]

    private var currentElement = ""
    private var currentChannelID = ""
    private var currentStart: Date?
    private var currentEnd: Date?
    private var currentTitle = ""
    private var currentDesc = ""
    private var currentCategory = ""
    private var textBuffer = ""

    private static let dateFormatterWithTZ: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMddHHmmss Z"
        return df
    }()

    private static let dateFormatterUTC: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMddHHmmss"
        return df
    }()

    static func fetchAndParse(urlString: String) async throws -> [String: [EPGProgram]] {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw URLError(.badURL)
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        return parse(data: data)
    }

    static func parse(data: Data) -> [String: [EPGProgram]] {
        let instance = XMLTVParser()
        let xml = XMLParser(data: data)
        xml.delegate = instance
        xml.parse()
        for key in instance.programsByChannel.keys {
            instance.programsByChannel[key]?.sort { $0.startTime < $1.startTime }
        }
        return instance.programsByChannel
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        textBuffer = ""
        if currentElement == "programme" {
            currentChannelID = attributeDict["channel"] ?? ""
            currentStart = Self.parseXMLTVDate(attributeDict["start"])
            currentEnd = Self.parseXMLTVDate(attributeDict["stop"])
            currentTitle = ""
            currentDesc = ""
            currentCategory = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        switch lower {
        case "title":
            if currentTitle.isEmpty { currentTitle = trimmed }
        case "desc":
            if currentDesc.isEmpty { currentDesc = trimmed }
        case "category":
            if currentCategory.isEmpty { currentCategory = trimmed }
        case "programme":
            if !currentChannelID.isEmpty,
               let start = currentStart,
               let end = currentEnd,
               end > start {
                let program = EPGProgram(
                    id: "\(currentChannelID)-\(Int(start.timeIntervalSince1970))",
                    channelID: currentChannelID,
                    title: currentTitle.isEmpty ? "Live Broadcast" : currentTitle,
                    description: currentDesc,
                    category: currentCategory.isEmpty ? nil : currentCategory,
                    startTime: start,
                    endTime: end,
                    hasCatchup: false
                )
                programsByChannel[currentChannelID, default: []].append(program)
            }
        default:
            break
        }
        textBuffer = ""
    }

    static func parseXMLTVDate(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let date = dateFormatterWithTZ.date(from: raw) {
            return date
        }
        let prefix14 = String(raw.prefix(14))
        return dateFormatterUTC.date(from: prefix14)
    }
}
