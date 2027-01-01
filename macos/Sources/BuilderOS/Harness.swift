/// Screenshot driver hook. This is a no-op in the app; `scripts/harness.sh` swaps in a
/// driver that photographs each page and exits. Nothing here runs in normal use.
@MainActor
enum Harness {
    static func startIfRequested(model: AppModel) {}
}
