import Synchronization

/// A converter may ask for input repeatedly. Transfer ownership to the first
/// request and never let a second callback reuse the same mutable buffer.
final class SingleUse<Value>: Sendable {
    private let slot: Mutex<Value?>

    init(_ value: sending Value) { slot = Mutex(value) }

    func take() -> sending Value? {
        slot.withLock { value in
            let result = value
            value = nil
            return result
        }
    }
}
