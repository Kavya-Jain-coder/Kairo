import Foundation
import IOKit.ps

/// Live readings of this Mac. Rates are measured between two calls to `sample()`.
actor Telemetry {
    struct Reading: Sendable { var cpu = 0.0, mem = 0.0, memUsed = 0.0, memTotal = 0.0, swap = 0.0, battery: Int?, charging = false, minutesLeft: Int?, down = 0.0, up = 0.0, diskFree = 0.0, diskTotal = 0.0, uptime = "" }
    private var ticks: (busy: UInt64, all: UInt64)?, net: [String: (UInt32, UInt32)] = [:], at = Date.distantPast
    private let host = mach_host_self()

    func sample() -> Reading {
        var r = Reading()
        var c = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / 4)
        if withUnsafeMutablePointer(to: &c, { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) } }) == KERN_SUCCESS {
            let t = [c.cpu_ticks.0, c.cpu_ticks.1, c.cpu_ticks.2, c.cpu_ticks.3].map(UInt64.init), all = t.reduce(0, +), busy = all - t[2]
            if let p = ticks, all > p.all { r.cpu = Double(busy &- p.busy) / Double(all - p.all) }; ticks = (busy, all)
        }
        var v = vm_statistics64(), m = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
        if withUnsafeMutablePointer(to: &v, { $0.withMemoryRebound(to: integer_t.self, capacity: Int(m)) { host_statistics64(host, HOST_VM_INFO64, $0, &m) } }) == KERN_SUCCESS {
            let page = Double(getpagesize()), used = (Double(v.internal_page_count) - Double(v.purgeable_count) + Double(v.wire_count) + Double(v.compressor_page_count)) * page
            r.memTotal = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824; r.memUsed = used / 1_073_741_824; r.mem = min(1, max(0, r.memUsed / r.memTotal))
        }
        var sw = xsw_usage(), sz = MemoryLayout<xsw_usage>.size; if sysctlbyname("vm.swapusage", &sw, &sz, nil, 0) == 0 { r.swap = Double(sw.xsu_used) / 1_073_741_824 }
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for s in list { if let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
                r.battery = d[kIOPSCurrentCapacityKey] as? Int; r.charging = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
                if let t = d[r.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int, t > 0 { r.minutesLeft = t } } }
        }
        var ifs: UnsafeMutablePointer<ifaddrs>?, now: [String: (UInt32, UInt32)] = [:], dt = max(0.2, Date().timeIntervalSince(at)); if getifaddrs(&ifs) == 0 {
            var p = ifs; while let i = p { let name = String(cString: i.pointee.ifa_name)
                if name.hasPrefix("en"), let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_LINK), let d = i.pointee.ifa_data?.assumingMemoryBound(to: if_data.self).pointee { now[name] = (d.ifi_ibytes, d.ifi_obytes) }
                p = i.pointee.ifa_next }
            freeifaddrs(ifs) }
        if at == .distantPast { dt = .infinity }
        for (k, b) in now { if let a = net[k] { r.down += Double(b.0 &- a.0) / dt; r.up += Double(b.1 &- a.1) / dt } }; net = now; at = Date()
        if let d = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) { r.diskFree = Double(d.volumeAvailableCapacityForImportantUsage ?? 0) / 1e9; r.diskTotal = Double(d.volumeTotalCapacity ?? 0) / 1e9 }
        var boot = timeval(), bs = MemoryLayout<timeval>.size; if sysctlbyname("kern.boottime", &boot, &bs, nil, 0) == 0 {
            let s = Int(Date().timeIntervalSince1970) - boot.tv_sec, d = s / 86400, h = s / 3600 % 24, m = s / 60 % 60; r.uptime = d > 0 ? "\(d) d \(h) h" : h > 0 ? "\(h) h \(m) min" : "\(m) min" }
        return r
    }
    static func rate(_ b: Double) -> String { b < 1000 ? "0 KB/s" : b < 999_500 ? String(format: "%.0f KB/s", b / 1000) : String(format: "%.1f MB/s", b / 1e6) }
}
