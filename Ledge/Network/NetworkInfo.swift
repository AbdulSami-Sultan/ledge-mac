import CoreWLAN
import Darwin
import Foundation
import Network

/// The connection this Mac is using right now.
struct LocalConnection: Equatable, Sendable {
    enum Kind: String, Sendable {
        case wifi = "Wi-Fi", ethernet = "Ethernet", cellular = "Cellular", other = "Network", offline = "Offline"

        var symbol: String {
            switch self {
            case .wifi: "wifi"
            case .ethernet: "cable.connector.horizontal"
            case .cellular: "antenna.radiowaves.left.and.right"
            case .other: "network"
            case .offline: "wifi.slash"
            }
        }
    }

    var kind: Kind = .offline
    var interfaceName: String?
    var localIP: String?
    var isExpensive = false
    /// Wi-Fi only.
    var rssi: Int?
    var noise: Int?
    var linkRateMbps: Double?
    var band: String?
    var channel: Int?

    /// Plain-words signal quality from RSSI (dBm).
    var signalQuality: String? {
        guard let rssi else { return nil }
        switch rssi {
        case (-55)...: return "Excellent"
        case -67 ..< -55: return "Good"
        case -75 ..< -67: return "Fair"
        default: return "Weak"
        }
    }

    /// 0...4 bars for the signal indicator.
    var signalBars: Int {
        guard let rssi else { return 0 }
        switch rssi {
        case (-55)...: return 4
        case -67 ..< -55: return 3
        case -75 ..< -67: return 2
        default: return 1
        }
    }
}

/// What the internet sees: public address, provider and rough location.
struct PublicConnection: Equatable, Sendable {
    var ip: String?
    var isp: String?
    var city: String?
    var region: String?
    var country: String?
    /// Cloudflare data center serving the test (airport code, e.g. "FRA").
    var server: String?

    var location: String? {
        let parts = [city, country].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

enum NetworkInfo {
    /// Reads the current path, interface address and Wi-Fi radio details.
    static func local(path: NWPath) -> LocalConnection {
        var connection = LocalConnection()
        guard path.status == .satisfied else { return connection }
        connection.isExpensive = path.isExpensive

        let interface = path.availableInterfaces.first { path.usesInterfaceType($0.type) } ?? path.availableInterfaces.first
        connection.interfaceName = interface?.name
        switch interface?.type {
        case .wifi: connection.kind = .wifi
        case .wiredEthernet: connection.kind = .ethernet
        case .cellular: connection.kind = .cellular
        default: connection.kind = .other
        }
        if let name = interface?.name {
            connection.localIP = ipv4Address(of: name)
        }

        if connection.kind == .wifi, let wifi = CWWiFiClient.shared().interface(), wifi.powerOn() {
            let rssi = wifi.rssiValue()
            if rssi != 0 { connection.rssi = rssi }
            let noise = wifi.noiseMeasurement()
            if noise != 0 { connection.noise = noise }
            let rate = wifi.transmitRate()
            if rate > 0 { connection.linkRateMbps = rate }
            if let channel = wifi.wlanChannel() {
                connection.channel = channel.channelNumber
                connection.band = switch channel.channelBand {
                case .band2GHz: "2.4 GHz"
                case .band5GHz: "5 GHz"
                case .band6GHz: "6 GHz"
                default: nil
                }
            }
        }
        return connection
    }

    private static func ipv4Address(of interfaceName: String) -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.ifa_name) == interfaceName
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }

    /// Public IP and test server from Cloudflare, provider and city from ipinfo.io.
    /// Each source is optional; whatever answers fills in its part.
    static func publicConnection() async -> PublicConnection {
        async let trace = cloudflareTrace()
        async let lookup = ipinfo()
        var result = PublicConnection()
        let (cloudflare, details) = await (trace, lookup)
        result.ip = cloudflare["ip"] ?? details["ip"]
        result.server = cloudflare["colo"]
        result.country = countryName(details["country"] ?? cloudflare["loc"])
        result.city = details["city"]
        result.region = details["region"]
        // ipinfo's "org" looks like "AS3320 Deutsche Telekom AG"; drop the AS number.
        if let org = details["org"] {
            let parts = org.split(separator: " ", maxSplits: 1)
            result.isp = parts.count == 2 && parts[0].hasPrefix("AS") ? String(parts[1]) : org
        }
        return result
    }

    private static func cloudflareTrace() async -> [String: String] {
        guard let url = URL(string: "https://speed.cloudflare.com/cdn-cgi/trace"),
              let text = await fetch(url).flatMap({ String(data: $0, encoding: .utf8) })
        else { return [:] }
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { values[String(pair[0])] = String(pair[1]) }
        }
        return values
    }

    private static func ipinfo() async -> [String: String] {
        guard let url = URL(string: "https://ipinfo.io/json"),
              let data = await fetch(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return json.compactMapValues { $0 as? String }
    }

    private static func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    private static func countryName(_ code: String?) -> String? {
        guard let code, code.count == 2 else { return code }
        return Locale.current.localizedString(forRegionCode: code) ?? code
    }
}
