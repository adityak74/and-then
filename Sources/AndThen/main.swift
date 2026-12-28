import AppKit

MainActor.assumeIsolated {
  let app = NSApplication.shared, delegate = AppDelegate()
  app.setActivationPolicy(.regular)
  app.delegate = delegate
  withExtendedLifetime(delegate) { app.run() }
}
