import Foundation

/// Bridge surface shared by the native shell and the Piik sidecar.
///
/// This mirrors the Android `NativeRuntime` facade: the shell owns one admitted
/// runtime, asks it for the entry URL, and retires it on Stop. The actual
/// local room service, signaling and P2P pipeline live in the Rust workspace
/// (`crates/server`, `crates/native`).
///
/// TODO(M2): replace `PiikRuntime` with a C ABI facade bound to an iOS
/// xcframework built from the Rust crates. Until then the shell falls back to
/// the public online channel so the WebView entry can be exercised.
protocol PiikRuntimeProtocol: AnyObject {
    /// URL the WebView should load once the runtime is admitted.
    var entryURL: URL { get }

    /// Boot the local runtime. Throws if admission fails.
    func start() throws

    /// Retire the runtime and join its background thread.
    func stop()
}

final class PiikRuntime: PiikRuntimeProtocol {
    static let shared = PiikRuntime()

    private(set) var isRunning = false

    /// Public online channel used until the local Rust runtime is wired in.
    private let fallbackURL = URL(string: "https://demo.piik.tv/")!

    var entryURL: URL { fallbackURL }

    func start() throws {
        // TODO(M2): boot the Rust local room runtime on loopback, mirroring
        // `crates/android`'s `app::serve_with_shell` lifecycle.
        isRunning = true
    }

    func stop() {
        // TODO(M2): stop the Rust runtime and join its worker thread.
        isRunning = false
    }
}
