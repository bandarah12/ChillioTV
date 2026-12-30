import Foundation
import Network
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

// MARK: - Local QR Companion HTTP Server for Phone-to-Apple-TV Pairing

struct PairedSourceSubmission: Decodable {
    let type: String
    let name: String
    let serverURL: String
    let username: String?
    let password: String?
    let apiToken: String?
    let epgURL: String?
    let tmdbKey: String?
    let openSubtitlesKey: String?
}

@MainActor
final class CompanionPairingServer: ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var pairingURLString: String = ""
    @Published private(set) var qrCodeImage: UIImage?
    @Published private(set) var lastReceivedMessage: String?

    var onReceiveSubmission: ((PairedSourceSubmission) -> Void)?

    private var listener: NWListener?
    private let port: UInt16 = 8484

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
            let nwListener = try NWListener(using: params, on: nwPort)

            nwListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    switch state {
                    case .ready:
                        self?.isRunning = true
                        self?.refreshAddressAndQR()
                    case .failed, .cancelled:
                        self?.isRunning = false
                    default:
                        break
                    }
                }
            }

            nwListener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }

            nwListener.start(queue: .global(qos: .userInitiated))
            self.listener = nwListener
            refreshAddressAndQR()
        } catch {
            isRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    private func refreshAddressAndQR() {
        let ip = Self.localWiFiIPAddress() ?? "apple-tv.local"
        let urlStr = "http://\(ip):\(port)"
        pairingURLString = urlStr
        qrCodeImage = Self.generateQRCode(from: urlStr)
    }

    nonisolated private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: .global(qos: .userInitiated))
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
            guard let self, let data, let requestText = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            let firstLine = requestText.components(separatedBy: "\r\n").first ?? ""
            if firstLine.hasPrefix("POST /api/pair") {
                let body = requestText.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
                if let bodyData = body.data(using: .utf8),
                   let submission = try? JSONDecoder().decode(PairedSourceSubmission.self, from: bodyData) {
                    Task { @MainActor in
                        self.lastReceivedMessage = submission.name
                        self.onReceiveSubmission?(submission)
                    }
                    let okJSON = #"{"status":"ok","message":"Added to ChillioTV on Apple TV"}"#
                    Self.sendHTTPResponse(connection: connection, status: "200 OK", contentType: "application/json", body: okJSON)
                } else {
                    Self.sendHTTPResponse(connection: connection, status: "400 Bad Request", contentType: "application/json", body: #"{"status":"error"}"#)
                }
            } else {
                Self.sendHTTPResponse(
                    connection: connection,
                    status: "200 OK",
                    contentType: "text/html; charset=utf-8",
                    body: Self.mobilePortalHTML
                )
            }
        }
    }

    nonisolated private static func sendHTTPResponse(
        connection: NWConnection,
        status: String,
        contentType: String,
        body: String
    ) {
        let bodyData = Data(body.utf8)
        let headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(bodyData.count)",
            "Access-Control-Allow-Origin: *",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")
        var payload = Data(headers.utf8)
        payload.append(bodyData)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: QR Code & Local IP Utilities

    static func generateQRCode(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    static func localWiFiIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    address = String(cString: hostname)
                    if name == "en0" { break }
                }
            }
        }
        return address
    }

    // MARK: Mobile Pairing Portal HTML

    nonisolated private static let mobilePortalHTML: String = """
    <!DOCTYPE html>
    <html lang="ar" dir="rtl">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width,initial-scale=1" />
      <title>ChillioTV — الاقتران السريع بـ Apple TV</title>
      <style>
        body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #080b12; color: #f5f7fa; margin: 0; padding: 20px; }
        .card { max-width: 460px; margin: 0 auto; background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.12); border-radius: 20px; padding: 22px; }
        h1 { font-size: 20px; margin: 0 0 6px; }
        p { font-size: 13px; color: #9aa4b2; margin: 0 0 18px; }
        label { display: block; font-size: 12px; color: #cbd5e1; margin: 12px 0 6px; }
        input, select { width: 100%; box-sizing: border-box; padding: 12px; border-radius: 12px; border: 1px solid rgba(255,255,255,0.16); background: rgba(0,0,0,0.45); color: #fff; font-size: 14px; }
        button { width: 100%; margin-top: 18px; padding: 14px; border-radius: 14px; border: none; background: #38bdf8; color: #041019; font-weight: 700; font-size: 15px; cursor: pointer; }
        .ok { margin-top: 14px; padding: 12px; border-radius: 10px; background: rgba(34,197,94,0.18); color: #86efac; display: none; text-align: center; font-size: 13px; }
      </style>
    </head>
    <body>
      <div class="card">
        <h1>ChillioTV • إرسال المصدر إلى Apple TV</h1>
        <p>الصق بيانات اشتراكك من جوالك ليتم تفعيلها فوراً على التلفاز بدون استخدام الريموت.</p>
        <label>نوع المصدر</label>
        <select id="type" onchange="toggleFields()">
          <option value="xtream">Xtream Codes (سيرفر + مستخدم + كلمة مرور)</option>
          <option value="m3u">رابط قائمة M3U / M3U8</option>
          <option value="stremio">إضافة Stremio / ChillLink (manifest.json)</option>
          <option value="real_debrid">Real-Debrid API Token</option>
        </select>
        <label>اسم المصدر</label>
        <input id="name" placeholder="مثال: اشتراكي الرئيسي" value="My IPTV" />
        <label id="urlLabel">رابط السيرفر أو القائمة</label>
        <input id="serverURL" dir="ltr" placeholder="http://server.example.com:8080" />
        <div id="xtreamFields">
          <label>اسم المستخدم (Username)</label>
          <input id="username" dir="ltr" placeholder="username" />
          <label>كلمة المرور (Password)</label>
          <input id="password" type="password" dir="ltr" placeholder="••••••••" />
        </div>
        <div id="tokenField" style="display:none">
          <label>رمز Real-Debrid API Token</label>
          <input id="apiToken" dir="ltr" placeholder="Bearer Token" />
        </div>
        <label>رابط دليل البرامج XMLTV EPG (اختياري)</label>
        <input id="epgURL" dir="ltr" placeholder="http://example.com/epg.xml" />
        <label>مفتاح TMDB API (اختياري لجلب البوسترات والتقييمات)</label>
        <input id="tmdbKey" dir="ltr" placeholder="TMDB v3 API Key" />
        <button onclick="submitSource()">إرسال إلى Apple TV الآن</button>
        <div id="okBox" class="ok">تم الإرسال بنجاح إلى شاشة Apple TV!</div>
      </div>
      <script>
        function toggleFields() {
          const t = document.getElementById('type').value;
          document.getElementById('xtreamFields').style.display = (t === 'xtream') ? 'block' : 'none';
          document.getElementById('tokenField').style.display = (t === 'real_debrid') ? 'block' : 'none';
        }
        async function submitSource() {
          const payload = {
            type: document.getElementById('type').value,
            name: document.getElementById('name').value || 'Chillio Source',
            serverURL: document.getElementById('serverURL').value,
            username: document.getElementById('username').value,
            password: document.getElementById('password').value,
            apiToken: document.getElementById('apiToken').value,
            epgURL: document.getElementById('epgURL').value,
            tmdbKey: document.getElementById('tmdbKey').value
          };
          const res = await fetch('/api/pair', { method: 'POST', body: JSON.stringify(payload) });
          if (res.ok) { document.getElementById('okBox').style.display = 'block'; }
        }
      </script>
    </body>
    </html>
    """
}
