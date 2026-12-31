import UIKit
import XCTest

// Opens Active Aging in Safari on an iPhone, puts it on the Home Screen the
// way a person does, opens it from there and looks round the demo. Each step
// keeps a picture and a list of what was on the screen.
final class IPhoneTest: XCTestCase {
  let site = "https://active-aging-app.pages.dev/"
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  let web = XCUIApplication(bundleIdentifier: "com.apple.webapp")
  let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/iphone-test")
  let began = Date()
  var count = 0

  override func setUp() {
    super.setUp()
    continueAfterFailure = true
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  func say(_ words: String) {
    let line = String(format: "%6.1f s  %@\n", Date().timeIntervalSince(began), words)
    print(line)
    let file = folder.appendingPathComponent("steps.txt")
    if let old = try? String(contentsOf: file, encoding: .utf8) {
      try? (old + line).write(to: file, atomically: true, encoding: .utf8)
    } else {
      try? line.write(to: file, atomically: true, encoding: .utf8)
    }
  }

  // a picture of the whole screen, and what [app] shows in words
  @discardableResult
  func keep(_ name: String, _ app: XCUIApplication) -> [UInt8] {
    count += 1
    let base = String(format: "%02d-%@", count, name)
    let shot = XCUIScreen.main.screenshot()
    try? shot.pngRepresentation.write(to: folder.appendingPathComponent(base + ".png"))
    try? app.debugDescription.write(
      to: folder.appendingPathComponent(base + ".txt"), atomically: true, encoding: .utf8)
    say("picture \(base)")
    return small(shot)
  }

  // the picture as 60 by 130 greys, to compare two of them
  func small(_ shot: XCUIScreenshot) -> [UInt8] {
    guard let image = shot.image.cgImage else { return [] }
    let width = 60
    let height = 130
    var greys = [UInt8](repeating: 0, count: width * height)
    greys.withUnsafeMutableBytes { room in
      let page = CGContext(
        data: room.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue)
      page?.interpolationQuality = .medium
      page?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return greys
  }

  // Two different pages share little: a quarter of the picture or more is new.
  // A picture that's stuck is the same one again, whatever the words say.
  func share(_ one: [UInt8], _ other: [UInt8]) -> Double {
    guard !one.isEmpty, one.count == other.count else { return 0 }
    var new = 0
    for i in 0..<one.count where abs(Int(one[i]) - Int(other[i])) > 12 { new += 1 }
    return Double(new) / Double(one.count)
  }

  // Waits until the picture is a new one and has stopped moving. A busy Mac
  // draws a page several seconds after the tap.
  func drawn(after last: [UInt8]) {
    let from = Date()
    var before = small(XCUIScreen.main.screenshot())
    while Date().timeIntervalSince(from) < 45 {
      Thread.sleep(forTimeInterval: 1.5)
      let now = small(XCUIScreen.main.screenshot())
      if share(last, now) > 0.03 && share(before, now) < 0.005 {
        say(String(format: "drawn after %.0f s", Date().timeIntervalSince(from)))
        return
      }
      before = now
    }
    say("NOT DRAWN after 45 s")
  }

  func mustDiffer(_ one: [UInt8], _ other: [UInt8], _ pages: String) {
    let share = self.share(one, other)
    say(String(format: "%.0f%% of the picture is new, %@", share * 100, pages))
    XCTAssertGreaterThan(share, 0.03, "The picture is stuck: \(pages)")
  }

  // Waits for one of these in the app, and turns the words on whenever they're
  // off. They go off again only when the app has started afresh, which it does
  // by itself when the iPhone takes its drawing board away.
  func waitFor(_ names: [String], wait: TimeInterval) -> Bool {
    let end = Date().addingTimeInterval(wait)
    var turnedOn = 0
    repeat {
      if find(names, in: web, wait: 0.1) != nil { return true }
      if find(["Enable accessibility"], in: web, wait: 0.1) != nil {
        tap(["Enable accessibility"], in: web, wait: 1)
        turnedOn += 1
        if turnedOn > 1 { say("THE APP OPENED AGAIN BY ITSELF") }
        rest(2)
      }
      if find(["The screen stopped*"], in: web, wait: 0.1) != nil {
        say("THE APP ASKS TO BE OPENED AGAIN")
        tap(["Open again"], in: web, wait: 1)
        rest(5)
      }
    } while Date() < end
    say("NOT FOUND: \(names.joined(separator: " or "))")
    return false
  }

  // The first thing on the screen with one of these names, in this order. A
  // name that ends in * is only the beginning of the words.
  func find(_ names: [String], in app: XCUIApplication, wait: TimeInterval) -> XCUIElement? {
    let end = Date().addingTimeInterval(wait)
    repeat {
      for name in names {
        let match: NSPredicate
        if name.hasSuffix("*") {
          match = NSPredicate(format: "label BEGINSWITH[c] %@", String(name.dropLast()))
        } else {
          match = NSPredicate(format: "label ==[c] %@ OR identifier ==[c] %@", name, name)
        }
        let all = app.descendants(matching: .any).matching(match)
        let many = min(all.count, 6)
        for i in 0..<many {
          let one = all.element(boundBy: i)
          if one.exists && one.isHittable { return one }
        }
      }
      Thread.sleep(forTimeInterval: 0.4)
    } while Date() < end
    return nil
  }

  @discardableResult
  func tap(_ names: [String], in app: XCUIApplication, wait: TimeInterval = 10) -> Bool {
    guard let one = find(names, in: app, wait: wait) else {
      say("NOT FOUND: \(names.joined(separator: " or "))")
      return false
    }
    say("tap \(one.label.isEmpty ? one.identifier : one.label)")
    one.tap()
    return true
  }

  func rest(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

  // 1 to 3: the site in Safari, onto the Home Screen, and opened from there.
  // The picture of the welcome page, or nil when it didn't come up.
  func install() -> [UInt8]? {
    // 1. the site in Safari
    safari.launch()
    rest(3)
    keep("safari", safari)
    tap(["Continue", "Not Now"], in: safari, wait: 2)
    if let url = URL(string: site) { safari.open(url) }
    say("asked for the site")
    rest(1)
    keep("opening", safari)
    let ready = find(["Try demo", "Enable accessibility"], in: safari, wait: 90)
    say(ready == nil ? "NOT FOUND: the welcome page" : "the welcome page is up")
    rest(2)
    keep("welcome", safari)
    tap(["Enable accessibility"], in: safari, wait: 2)
    rest(2)
    keep("welcome-words", safari)

    // 2. Add to Home Screen, from the three dots beside the address. Each
    // picture waits until the iPhone has drawn everything.
    tap(["MoreMenuButton", "More"], in: safari)
    _ = find(["Share", "ShareButton"], in: safari, wait: 20)
    rest(3)
    keep("dots-menu", safari)
    tap(["Share", "ShareButton", "Share*"], in: safari)
    if find(["View More", "Add to Home Screen"], in: safari, wait: 30) == nil {
      say("NOT FOUND: the share sheet")
    }
    rest(8)
    keep("share", safari)
    if find(["Add to Home Screen"], in: safari, wait: 2) == nil {
      say("Add to Home Screen is behind View More")
      tap(["View More"], in: safari)
      _ = find(["Add to Home Screen"], in: safari, wait: 20)
      rest(4)
      keep("share-more", safari)
    }
    tap(["Add to Home Screen"], in: safari)
    let toggle = safari.switches["Open as Web App"]
    say(toggle.waitForExistence(timeout: 60)
      ? "Open as Web App is \(toggle.value ?? "?")" : "NOT FOUND: Open as Web App")
    rest(6)
    keep("add", safari)
    let added = tap(["Add"], in: safari, wait: 30)
    rest(5)
    keep("added", home)
    XCTAssertTrue(added, "Add to Home Screen didn't finish")

    // 3. from the Home Screen, the way a person opens it
    XCUIDevice.shared.press(.home)
    rest(2)
    keep("home-screen", home)
    var icon = find(["Active Aging"], in: home, wait: 5)
    if icon == nil {
      home.swipeLeft()
      rest(1.5)
      keep("home-screen-2", home)
      icon = find(["Active Aging"], in: home, wait: 5)
    }
    guard let icon = icon else {
      XCTFail("The icon isn't on the Home Screen")
      return nil
    }
    icon.tap()
    say("opened from the icon")
    rest(1)
    keep("app-opening", home)
    let up = waitFor(["Try demo"], wait: 240)
    say(up ? "the app is up" : "NOT FOUND: the welcome page in the app")
    XCTAssertTrue(up, "The app didn't open from the icon")
    rest(4)
    return keep("app-welcome", web)
  }

  // The newest build on the site, or empty when it can't be read.
  func newest() -> String {
    var words = ""
    let done = DispatchSemaphore(value: 0)
    var ask = URLRequest(url: URL(string: site + "build.txt")!)
    ask.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    URLSession.shared.dataTask(with: ask) { data, answer, _ in
      if (answer as? HTTPURLResponse)?.statusCode == 200, let data = data {
        words = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 30)
    return words.range(of: "^[0-9a-f]{40}$", options: .regularExpression) == nil ? "" : words
  }

  // Opens the app from its icon and keeps a picture as often as the iPhone can
  // take one, to see what's on the screen before the app is.
  func openWatching(_ name: String, seconds: TimeInterval = 9) {
    if find(["Active Aging"], in: home, wait: 3) == nil {
      home.swipeLeft()
      rest(2)
    }
    tap(["Active Aging"], in: home)
    let from = Date()
    var seen: [String] = []
    var i = 0
    while Date().timeIntervalSince(from) < seconds {
      let at = Date().timeIntervalSince(from)
      let shot = XCUIScreen.main.screenshot()
      let grey = small(shot)
      let white = grey.filter { $0 > 250 }.count * 100 / max(grey.count, 1)
      let black = grey.filter { $0 < 6 }.count * 100 / max(grey.count, 1)
      seen.append(String(format: "%.1f s: %d%% white, %d%% black", at, white, black))
      try? shot.image.jpegData(compressionQuality: 0.6)?.write(
        to: folder.appendingPathComponent(String(format: "%@-%02d.jpg", name, i)))
      i += 1
    }
    say("\(name): " + seen.joined(separator: " | "))
  }

  // what the bottom of Me says, like "Active Aging, version 4.18"
  func version() -> String {
    guard waitFor(["Me, tab*"], wait: 120) else { return "no Me tab" }
    tap(["Me, tab*"], in: web)
    rest(3)
    for _ in 0..<14 {
      if let line = find(["Active Aging, version*"], in: web, wait: 0.5) { return line.label }
      web.swipeUp()
      rest(1)
    }
    return "not found"
  }

  // The site changes while the app is on the Home Screen, open in the
  // background. Then it's opened again, closed and opened, and put on the Home
  // Screen anew, and each time this says which version it is.
  func testNewVersion() {
    let old = newest()
    say("the site has \(old.prefix(7))")
    guard install() != nil else { return }
    tap(["Try demo"], in: web)
    say("before: \(version())")
    tap(["Home, tab*", "Home"], in: web)
    rest(2)
    XCUIDevice.shared.press(.home)
    let left = Date()
    say("waiting for a new version")
    var now = old
    while now == old || now.isEmpty {
      if Date().timeIntervalSince(left) > 3 * 3600 {
        say("NOTHING NEW came in 3 hours")
        return
      }
      rest(20)
      now = newest()
    }
    say("the site has \(now.prefix(7)) now")
    // the older app looks for a new one only after 5 minutes away
    let away = Date().timeIntervalSince(left)
    if away < 330 { rest(330 - away) }
    try? now.write(to: folder.appendingPathComponent("changed.txt"), atomically: true, encoding: .utf8)
    rest(10)

    openWatching("a-was-open", seconds: 20)
    say("was open in the background: \(version())")
    keep("was-open", web)

    for look in ["light", "dark"] {
      XCUIDevice.shared.appearance = look == "dark" ? .dark : .light
      web.terminate()
      rest(2)
      XCUIDevice.shared.press(.home)
      rest(3)
      openWatching("b-closed-\(look)")
      say("closed and opened, \(look): \(version())")
    }

    // off the Home Screen, and put there again by the new version
    XCUIDevice.shared.appearance = .light
    web.terminate()
    rest(2)
    XCUIDevice.shared.press(.home)
    rest(2)
    find(["Active Aging"], in: home, wait: 5)?.press(forDuration: 1.6)
    rest(2)
    keep("icon-menu", home)
    tap(["Delete Bookmark", "Remove App", "Delete App"], in: home, wait: 5)
    rest(2)
    tap(["Delete"], in: home, wait: 5)
    rest(3)
    _ = install()
    for look in ["light", "dark"] {
      XCUIDevice.shared.appearance = look == "dark" ? .dark : .light
      web.terminate()
      rest(2)
      XCUIDevice.shared.press(.home)
      rest(3)
      openWatching("c-added-again-\(look)")
    }
    _ = waitFor(["Try demo", "Home, tab*"], wait: 90)
    keep("added-again", web)
  }

  func testInstallAndUse() {
    guard var last = install() else { return }

    // 4. round the demo, which never asks for a name on the way in
    tap(["Try demo"], in: web)
    var asked = false
    var open = false
    var end = Date().addingTimeInterval(90)
    while !open && Date() < end {
      if find(["Enable accessibility"], in: web, wait: 0.1) != nil {
        say("THE APP OPENED AGAIN BY ITSELF, on the way into the demo")
        _ = waitFor(["Try demo", "Home, tab*", "What should we call you?"], wait: 200)
        if find(["Try demo"], in: web, wait: 0.1) != nil { tap(["Try demo"], in: web) }
        end = Date().addingTimeInterval(90)
      }
      if !asked && find(["What should we call you?"], in: web, wait: 0.1) != nil {
        asked = true
        keep("asked-for-a-name", web)
      }
      open = find(["Home, tab*"], in: web, wait: 0.1) != nil
    }
    say(open ? "the demo is open" : "NOT FOUND: the demo")
    XCTAssertTrue(open, "The demo didn't open")
    XCTAssertFalse(asked, "The demo asked for a name")
    drawn(after: last)
    let demo = keep("demo-home", web)
    mustDiffer(last, demo, "welcome to demo")
    last = demo
    web.swipeUp()
    rest(2)
    tap(["Add 1 glass of water*", "1 glass*"], in: web)
    XCTAssertNil(find(["Another size"], in: web, wait: 4), "Adding a glass opened the Water page")
    last = keep("demo-glass", web)
    for name in ["Week", "Family", "Me"] {
      let there = waitFor(["\(name), tab*"], wait: 90) && tap(["\(name), tab*"], in: web)
      XCTAssertTrue(there, "No way to \(name)")
      drawn(after: last)
      let page = keep("demo-\(name.lowercased())", web)
      if there { mustDiffer(last, page, "to \(name)") }
      last = page
    }
    tap(["Home, tab*", "Home"], in: web)
    rest(2)
    web.swipeUp()
    rest(1)
    keep("demo-scrolled", web)

    // 5. closed and opened again: it goes on where it was
    web.terminate()
    rest(2)
    XCUIDevice.shared.press(.home)
    rest(3)
    if find(["Active Aging"], in: home, wait: 3) == nil {
      home.swipeLeft()
      rest(2)
    }
    tap(["Active Aging"], in: home)
    let on = waitFor(["Week, tab*"], wait: 240)
    say(on ? "still in the demo after closing it" : "NOT FOUND: the demo, after closing it")
    rest(3)
    keep("opened-again", web)
    XCTAssertTrue(on, "The demo is gone after closing the app")

    // 6. and once more in Safari, to see it start again with everything kept
    safari.activate()
    rest(3)
    keep("safari-again", safari)
  }
}
