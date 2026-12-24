// Runs one build of Margin the way a person would and prints what it cost, as `metric<TAB>value`.
//   measure EXECUTABLE HOME start ROUNDS      time from launch to a window on the screen
//   measure EXECUTABLE HOME use               memory, CPU at rest, per key, and the shortcut
// Needs Accessibility permission, to type.
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 4 else { fatalError("measure EXECUTABLE HOME start|use [ROUNDS]") }
let (executable, home, mode) = (args[1], args[2], args[3])
func say(_ name: String, _ value: Double) { print("\(name)\t\(String(format: "%.3f", value))") }

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
func rest(_ seconds: Double) { usleep(UInt32(seconds * 1e6)) }

/// How many windows of the program can be seen. The menu bar item is a window too, but a small one.
func windows(_ pid: pid_t) -> Int {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.filter {
        guard $0[kCGWindowOwnerPID as String] as? pid_t == pid,
              let box = $0[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
        return (box["Width"] ?? 0) > 200 && (box["Height"] ?? 0) > 100 && ($0[kCGWindowAlpha as String] as? Double ?? 0) > 0.01
    }.count
}

/// Milliseconds until `done`, looking every half a millisecond.
func wait(from start: Double, _ done: () -> Bool) -> Double {
    while !done() {
        if now() - start > 15_000 { fatalError("nothing happened for 15 s") }
        usleep(500)
    }
    return now() - start
}

func launch() -> (Process, Double) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: executable)
    p.environment = ProcessInfo.processInfo.environment.merging(["MARGIN_HOME": home]) { $1 }
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    let start = now()
    try! p.run()
    return (p, wait(from: start) { windows(p.processIdentifier) > 0 })
}

func quit(_ p: Process) {
    p.terminate()
    p.waitUntilExit()
}

struct Cost { var cpu = 0.0, wakeups = 0.0, memory = 0.0, peak = 0.0 }

func cost(_ pid: pid_t) -> Cost {
    var info = rusage_info_v4()
    let ok = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    guard ok == 0 else { fatalError("the program is gone") }
    // Mach time units, which are not nanoseconds on Apple silicon.
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(info.ri_user_time + info.ri_system_time)
    return Cost(cpu: ticks * Double(base.numer) / Double(base.denom) / 1e6,
                wakeups: Double(info.ri_pkg_idle_wkups + info.ri_interrupt_wkups),
                memory: Double(info.ri_phys_footprint) / 1_048_576,
                peak: Double(info.ri_lifetime_max_phys_footprint) / 1_048_576)
}

func atRest(_ name: String, _ pid: pid_t, _ seconds: Double) {
    let before = cost(pid)
    rest(seconds)
    let after = cost(pid)
    say("\(name)-cpu", (after.cpu - before.cpu) / seconds / 10)  // % of one core
    say("\(name)-wakeups", (after.wakeups - before.wakeups) / seconds)
    say("\(name)-memory", after.memory)
}

let codes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
    "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "\n": 36,
    " ": 49, "-": 27, "=": 24, "/": 44, ".": 47,
]

func press(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap)
    }
}

/// Types at `rate` keys a second, whatever the program does with them.
func type(_ text: String, rate: Double) {
    let start = now()
    for (i, c) in text.enumerated() {
        press(codes[c]!)
        while now() - start < Double(i + 1) * 1000 / rate { usleep(500) }
    }
}

func saved(_ text: String) -> Bool {
    let notes = home + "/notes"
    let files = (try? FileManager.default.contentsOfDirectory(atPath: notes)) ?? []
    return files.contains { ((try? String(contentsOfFile: "\(notes)/\($0)", encoding: .utf8)) ?? "").contains(text) }
}

setvbuf(stdout, nil, _IOLBF, 0)
switch mode {
case "start":
    for _ in 0..<(Int(args.count > 4 ? args[4] : "1") ?? 1) {
        let (p, ms) = launch()
        say("start", ms)
        rest(0.7)
        quit(p)
        rest(0.3)
    }
default:
    let (p, _) = launch()
    let pid = p.processIdentifier
    rest(4)
    atRest("rest", pid, 12)

    // The end of the note, a new line, then a budget at 8 keys a second.
    press(125, .maskCommand)
    press(36)
    rest(0.5)
    let text = "\nrent = 1850\nfood = 420\nrent - food\nwe walk to the river and back 12 / 5\n9 - 2.5\nthe quick brown fox"
    let before = cost(pid)
    type(text, rate: 8)
    rest(0.5)
    let after = cost(pid)
    say("key-cpu", (after.cpu - before.cpu) / Double(text.count))
    say("typing-memory", after.memory)
    rest(2.5)
    say("typed", saved(text) ? 1 : 0)

    let combo: CGEventFlags = [.maskControl, .maskCommand]
    for _ in 0..<5 {
        for (name, there) in [("hide", 0), ("show", 1)] {
            let start = now()
            press(45, combo)
            say(name, wait(from: start) { min(windows(pid), 1) == there })
            rest(0.6)
        }
    }
    press(45, combo)
    rest(3)
    atRest("hidden", pid, 10)
    say("peak-memory", cost(pid).peak)
    quit(p)
}
