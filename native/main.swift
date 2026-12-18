import AppKit

let app = NSApplication.shared
if CommandLine.arguments.contains("--smoke-test") {
    app.setActivationPolicy(.prohibited)
    try smokeTest()
} else {
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    app.delegate = delegate
    _ = NSDocumentController.shared
    installMenus(app)
    withExtendedLifetime(delegate) { app.run() }
}
