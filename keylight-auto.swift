// keylight-auto: turns an Elgato Key Light on while the desk webcam is in use
// and off again when it stops. Only the cameras named in KEYLIGHT_CAMERAS count,
// and if the light isn't reachable (not on the home network) it does nothing.
// When the camera stops, the light goes off, even if you'd turned it on by hand.
//
// Build:  swiftc -O keylight-auto.swift -o keylight-auto
// Run:    keylight-auto           runs forever (started by the LaunchAgent)
//         keylight-auto --status  prints camera and light state once
//
// Settings come from environment variables, set in
// ~/Library/LaunchAgents/local.keylight-auto.plist:
//   KEYLIGHT_HOST       light's IP address (best: a fixed DHCP reservation) or .local hostname
//   KEYLIGHT_PORT       light's API port (9123)
//   KEYLIGHT_CAMERAS    comma-separated camera name fragments that trigger the light (C920)
//   KEYLIGHT_POLL       seconds between camera checks (2)
//   KEYLIGHT_OFF_DELAY  seconds the camera must stay off before the light goes off (6)
//   KEYLIGHT_ON_RETRY   seconds to keep trying to reach the light after the camera starts (30)

import CoreMediaIO
import Foundation

let env = ProcessInfo.processInfo.environment
let lightHost = env["KEYLIGHT_HOST"] ?? "10.7.7.33"
let lightPort = env["KEYLIGHT_PORT"] ?? "9123"
let triggerCameras = (env["KEYLIGHT_CAMERAS"] ?? "C920")
    .split(separator: ",")
    .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    .filter { !$0.isEmpty }
let pollSeconds = Double(env["KEYLIGHT_POLL"] ?? "") ?? 2
let offDelaySeconds = Double(env["KEYLIGHT_OFF_DELAY"] ?? "") ?? 6
let onRetrySeconds = Double(env["KEYLIGHT_ON_RETRY"] ?? "") ?? 30

let timestamp: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
}()

func log(_ message: String) {
    print("\(timestamp.string(from: Date())) \(message)")
    fflush(stdout)
}

// Cameras, via CoreMediaIO. Reading "is running somewhere" doesn't open the
// camera and doesn't need camera permission.

func propertyAddress(_ selector: Int) -> CMIOObjectPropertyAddress {
    CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(selector),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
}

func allCameras() -> [CMIOObjectID] {
    let system = CMIOObjectID(kCMIOObjectSystemObject)
    var addr = propertyAddress(kCMIOHardwarePropertyDevices)
    var size: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == 0, size > 0 else { return [] }
    var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
    var used: UInt32 = 0
    guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &ids) == 0 else { return [] }
    return ids
}

func cameraName(_ id: CMIOObjectID) -> String {
    var addr = propertyAddress(kCMIOObjectPropertyName)
    var name: Unmanaged<CFString>?
    var used: UInt32 = 0
    let size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard CMIOObjectGetPropertyData(id, &addr, 0, nil, size, &used, &name) == 0, let name else { return "?" }
    return name.takeRetainedValue() as String
}

func cameraIsInUse(_ id: CMIOObjectID) -> Bool {
    var addr = propertyAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
    var running: UInt32 = 0
    var used: UInt32 = 0
    let size = UInt32(MemoryLayout<UInt32>.size)
    guard CMIOObjectGetPropertyData(id, &addr, 0, nil, size, &used, &running) == 0 else { return false }
    return running != 0
}

func isTrigger(_ name: String) -> Bool {
    let lower = name.lowercased()
    return triggerCameras.contains { lower.contains($0) }
}

/// Names of trigger cameras that are in use right now.
func triggerCamerasInUse() -> [String] {
    allCameras().filter(cameraIsInUse).map(cameraName).filter(isTrigger)
}

// The light's HTTP API.

/// The light doesn't answer on its IPv6 address, so look up the IPv4 one.
func resolveIPv4(_ host: String) -> String? {
    var hints = addrinfo()
    hints.ai_family = AF_INET
    hints.ai_socktype = SOCK_STREAM
    var result: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, nil, &hints, &result) == 0, let info = result else { return nil }
    defer { freeaddrinfo(result) }
    var addr = info.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
    var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN))
    return String(cString: buf)
}

/// Returns the light's JSON reply, or nil if it couldn't be reached.
func callLight(_ method: String, body: String? = nil) -> [String: Any]? {
    guard let ip = resolveIPv4(lightHost),
          let url = URL(string: "http://\(ip):\(lightPort)/elgato/lights") else { return nil }
    var req = URLRequest(url: url, timeoutInterval: 3)
    req.httpMethod = method
    if let body {
        req.httpBody = Data(body.utf8)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    var reply: [String: Any]?
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: req) { data, response, _ in
        if let data, (response as? HTTPURLResponse)?.statusCode == 200 {
            reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 5)
    return reply
}

/// true/false for on/off, nil if the light can't be reached.
func lightIsOn() -> Bool? {
    guard let lights = callLight("GET")?["lights"] as? [[String: Any]], let light = lights.first else { return nil }
    return light["on"] as? Int == 1
}

/// Returns whether the light accepted the change.
func setLight(on: Bool) -> Bool {
    callLight("PUT", body: #"{"numberOfLights":1,"lights":[{"on":\#(on ? 1 : 0)}]}"#) != nil
}

if CommandLine.arguments.contains("--status") {
    let cameras = allCameras().map { id in
        let name = cameraName(id)
        return "\(name)=\(cameraIsInUse(id) ? "ON" : "off")\(isTrigger(name) ? " [trigger]" : "")"
    }
    print("cameras: \(cameras.joined(separator: ", "))")
    switch lightIsOn() {
    case true?: print("light:   on")
    case false?: print("light:   off")
    case nil: print("light:   unreachable")
    }
    exit(0)
}

// CoreMediaIO only updates its camera list (docking, unplugging, USB
// re-enumeration) when it can deliver change notifications. Subscribe to them
// and poll from the main run loop instead of sleeping, or a long-running
// process keeps checking a camera that no longer exists.
do {
    var addr = propertyAddress(kCMIOHardwarePropertyDevices)
    CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &addr, DispatchQueue.main) { _, _ in
        tick()
    }
}

log("started; light=\(lightHost):\(lightPort) cameras=\(triggerCameras) poll=\(pollSeconds)s")

var knownCameras: [String] = []
var cameraOnSince: Date?   // set while a trigger camera is in use
var cameraOffSince: Date?  // set while waiting out the off delay
var decided = false        // already handled the light for this camera session
var atHome = false         // the light answered during this camera session

func tick() {
    let cameras = allCameras().map(cameraName).sorted()
    if cameras != knownCameras {
        log("cameras: \(cameras.joined(separator: ", "))")
        knownCameras = cameras
    }

    let inUse = triggerCamerasInUse()
    let now = Date()

    if !inUse.isEmpty {
        cameraOffSince = nil
        if cameraOnSince == nil {
            cameraOnSince = now
            decided = false
            log("camera on: \(inUse.joined(separator: ", "))")
        }
        if !decided {
            switch lightIsOn() {
            case true?:
                log("light already on")
                atHome = true
                decided = true
            case false?:
                atHome = true
                decided = setLight(on: true)
                log(decided ? "light -> ON" : "failed to turn light on")
            case nil:
                if now.timeIntervalSince(cameraOnSince!) > onRetrySeconds {
                    log("light unreachable (not home?); skipping this session")
                    decided = true
                }
            }
        }
    } else if cameraOnSince != nil {
        let offSince = cameraOffSince ?? now
        cameraOffSince = offSince
        if now.timeIntervalSince(offSince) >= offDelaySeconds {
            log("camera off")
            if atHome {
                log(setLight(on: false) ? "light -> OFF" : "light unreachable; couldn't turn it off")
            }
            cameraOnSince = nil
            cameraOffSince = nil
            atHome = false
        }
    }
}

tick()
Timer.scheduledTimer(withTimeInterval: pollSeconds, repeats: true) { _ in tick() }
RunLoop.main.run()
