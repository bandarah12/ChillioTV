import Foundation

// MARK: - OpenSubtitles REST API v1 & SRT/WebVTT Subtitle Cue Engine

struct SubtitleTrackInfo: Identifiable, Hashable, Codable {
    var id: String
    var languageCode: String
    var languageName: String
    var releaseName: String
    var fileID: Int?
    var inlineCues: [SubtitleCue]?
}

struct SubtitleCue: Identifiable, Hashable, Codable {
    var id: Int
    var startSeconds: Double
    var endSeconds: Double
    var text: String
}

actor OpenSubtitlesService {
    private let baseAPI = "https://api.opensubtitles.com/api/v1"

    private struct SearchResponse: Decodable {
        struct Entry: Decodable {
            struct Attributes: Decodable {
                struct FileObj: Decodable {
                    let file_id: Int
                    let file_name: String?
                }
                let language: String?
                let release: String?
                let files: [FileObj]?
            }
            let id: String
            let attributes: Attributes
        }
        let data: [Entry]?
    }

    private struct DownloadResponse: Decodable {
        let link: String?
    }

    func searchSubtitles(
        query: String,
        imdbID: String?,
        tmdbID: Int?,
        languages: String = "ar,en",
        apiKey: String
    ) async throws -> [SubtitleTrackInfo] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty,
              var comps = URLComponents(string: "\(baseAPI)/subtitles") else {
            return []
        }

        var items = [URLQueryItem(name: "languages", value: languages)]
        if let imdbID, !imdbID.isEmpty {
            let numeric = imdbID.replacingOccurrences(of: "tt", with: "")
            items.append(URLQueryItem(name: "imdb_id", value: numeric))
        } else if let tmdbID {
            items.append(URLQueryItem(name: "tmdb_id", value: String(tmdbID)))
        } else {
            items.append(URLQueryItem(name: "query", value: query))
        }
        comps.queryItems = items

        guard let url = comps.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(trimmedKey, forHTTPHeaderField: "Api-Key")
        req.setValue("ChillioTV v1.0", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: req)
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)

        return (decoded.data ?? []).compactMap { item in
            guard let fileID = item.attributes.files?.first?.file_id else { return nil }
            let code = item.attributes.language ?? "ar"
            let langDisplay = Locale.current.localizedString(forLanguageCode: code) ?? code.uppercased()
            return SubtitleTrackInfo(
                id: "os-\(item.id)",
                languageCode: code,
                languageName: langDisplay,
                releaseName: item.attributes.release ?? "OpenSubtitles",
                fileID: fileID,
                inlineCues: nil
            )
        }
    }

    func downloadAndParseCues(fileID: Int, apiKey: String) async throws -> [SubtitleCue] {
        guard let url = URL(string: "\(baseAPI)/download") else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "Api-Key")
        req.setValue("ChillioTV v1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["file_id": fileID])

        let (data, _) = try await URLSession.shared.data(for: req)
        let resp = try JSONDecoder().decode(DownloadResponse.self, from: data)
        guard let link = resp.link, let srtURL = URL(string: link) else { return [] }

        let (srtData, _) = try await URLSession.shared.data(from: srtURL)
        let text = String(decoding: srtData, as: UTF8.self)
        return Self.parseSRT(text)
    }

    // MARK: SRT / WebVTT Parser

    static func parseSRT(_ rawText: String) -> [SubtitleCue] {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        var cueIndex = 1

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            guard let timingLineIdx = lines.firstIndex(where: { $0.contains("-->") }) else {
                continue
            }
            let parts = lines[timingLineIdx].components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]) else {
                continue
            }
            let textLines = lines[(timingLineIdx + 1)...]
                .map { $0.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression) }
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard !textLines.isEmpty else { continue }

            cues.append(
                SubtitleCue(
                    id: cueIndex,
                    startSeconds: start,
                    endSeconds: end,
                    text: textLines.joined(separator: "\n")
                )
            )
            cueIndex += 1
        }
        return cues
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let token = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
            .first
            .map(String.init) ?? ""
        let unified = token.replacingOccurrences(of: ",", with: ".")
        let comps = unified.split(separator: ":").compactMap { Double($0) }
        if comps.count == 3 {
            return comps[0] * 3600 + comps[1] * 60 + comps[2]
        } else if comps.count == 2 {
            return comps[0] * 60 + comps[1]
        }
        return nil
    }
}
