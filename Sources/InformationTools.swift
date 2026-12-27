import Darwin
import Foundation
import JavaScriptCore

extension MacTools {
    // MARK: Weather (Open-Meteo, no account needed; only the place name is sent)

    static let sky: [Int: String] = [0: "clear", 1: "mostly clear", 2: "partly cloudy", 3: "overcast", 45: "fog", 48: "freezing fog", 51: "light drizzle", 53: "drizzle", 55: "heavy drizzle", 56: "freezing drizzle", 57: "freezing drizzle", 61: "light rain", 63: "rain", 65: "heavy rain", 66: "freezing rain", 67: "freezing rain", 71: "light snow", 73: "snow", 75: "heavy snow", 77: "snow grains", 80: "light showers", 81: "showers", 82: "violent showers", 85: "snow showers", 86: "heavy snow showers", 95: "thunderstorm", 96: "thunderstorm with hail", 99: "thunderstorm with heavy hail"]
    private static let net = URLSession(configuration: .ephemeral) // keeps no record of the places asked about
    private func get(_ base: String, _ q: [String: String]) async throws -> Args {
        var c = URLComponents(string: base)!; c.queryItems = q.map { URLQueryItem(name: $0, value: $1) }
        var r = URLRequest(url: c.url!, timeoutInterval: 12); r.setValue("Kairo", forHTTPHeaderField: "User-Agent")
        let (d, _) = try await Self.net.data(for: r); return try JSONSerialization.jsonObject(with: d) as? Args ?? [:]
    }
    func weather(_ a: Args) async throws -> [Out] {
        let parts = str(a, "place").split(separator: ",").map { String($0).trimmed.lowercased() }; guard let city = parts.first, !city.isEmpty else { throw Fail("Which place?") }
        let found = try await get("https://geocoding-api.open-meteo.com/v1/search", ["name": city, "count": "10"])["results"] as? [Args] ?? []
        let hints = parts.dropFirst(); func fits(_ r: Args) -> Int { hints.filter { h in ["admin1", "admin2", "country", "country_code"].contains { (r[$0] as? String)?.lowercased().contains(h) ?? false } }.count }
        guard let p = found.enumerated().max(by: { (fits($0.element), -$0.offset) < (fits($1.element), -$1.offset) })?.element, let lat = p["latitude"] as? Double, let lon = p["longitude"] as? Double else { throw Fail("No place called \"\(str(a, "place"))\" was found.") }
        let at = ["latitude": "\(lat)", "longitude": "\(lon)", "timezone": "auto"], days = Int(min(7, max(1, num(a, "days") ?? 2)))
        async let air = try? get("https://air-quality-api.open-meteo.com/v1/air-quality", at.merging(["current": "us_aqi,pm2_5"]) { $1 })
        let w = try await get("https://api.open-meteo.com/v1/forecast", at.merging(["current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,precipitation", "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,sunrise,sunset", "forecast_days": "\(days)"]) { $1 })
        guard let c = w["current"] as? Args, let d = w["daily"] as? [String: [Any]] else { throw Fail("The weather service did not answer properly.") }
        func v(_ x: Any?) -> String { (x as? NSNumber).map { String(format: "%g", ($0.doubleValue * 10).rounded() / 10) } ?? "?" }
        func sky(_ x: Any?) -> String { Self.sky[(x as? NSNumber)?.intValue ?? -1] ?? "unknown" }
        var t = [p["name"], p["admin1"], p["country"]].compactMap { $0 as? String }.joined(separator: ", ")
        t += "\nNow (\((c["time"] as? String ?? "").suffix(5)) there): \(sky(c["weather_code"])), \(v(c["temperature_2m"]))°C, feels like \(v(c["apparent_temperature"]))°C, humidity \(v(c["relative_humidity_2m"]))%, wind \(v(c["wind_speed_10m"])) km/h, precipitation \(v(c["precipitation"])) mm"
        if let q = await air?["current"] as? Args { t += "\nAir quality: US AQI \(v(q["us_aqi"])), PM2.5 \(v(q["pm2_5"])) µg/m³" }
        for i in 0..<(d["time"]?.count ?? 0) { t += "\n\(d["time"]![i]): \(sky(d["weather_code"]?[i])), \(v(d["temperature_2m_min"]?[i])) to \(v(d["temperature_2m_max"]?[i]))°C, chance of rain \(v(d["precipitation_probability_max"]?[i]))% (\(v(d["precipitation_sum"]?[i])) mm), sunrise \((d["sunrise"]?[i] as? String ?? "").suffix(5)), sunset \((d["sunset"]?[i] as? String ?? "").suffix(5))" }
        return [.text(t + "\nSource: Open-Meteo.com")]
    }

    // MARK: Calculator

    func calculate(_ a: Args) async throws -> [Out] {
        let code = str(a, "code")
        return try await withCheckedThrowingContinuation { k in
            let th = Thread {
                autoreleasepool {
                    let ctx = JSContext()!; var log: [String] = [], oops: String?
                    typealias Limit = @convention(c) (OpaquePointer, Double, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
                    if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") { unsafeBitCast(f, to: Limit.self)(JSContextGetGroup(ctx.jsGlobalContextRef), 5, nil, nil) }
                    ctx.exceptionHandler = { _, e in oops = e?.toString() ?? "stopped" }
                    let out: @convention(block) () -> Void = { log.append((JSContext.currentArguments() as? [JSValue] ?? []).map { Self.show($0) }.joined(separator: " ")) }
                    ctx.evaluateScript("var console={}"); ctx.objectForKeyedSubscript("console").setObject(out, forKeyedSubscript: "log" as NSString)
                    let v = ctx.evaluateScript(code)
                    if let oops { k.resume(throwing: Fail("JavaScript error: \(oops.contains("terminated") || oops == "stopped" ? "it ran longer than 5 seconds" : oops)")) }
                    else { if let v, !v.isUndefined { log.append(Self.show(v)) }; k.resume(returning: [.text(log.isEmpty ? "(no output)" : log.joined(separator: "\n").clipped(12000))]) }
                }
            }
            th.stackSize = 8 << 20; th.start()
        }
    }
    private static func show(_ v: JSValue) -> String {
        if v.isObject, !v.isDate, let j = v.context.objectForKeyedSubscript("JSON").invokeMethod("stringify", withArguments: [v]), !j.isUndefined { return j.toString() }
        return v.toString() ?? ""
    }
}
