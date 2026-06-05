import Foundation

/// Serializes async tasks — ensures only one request runs at a time.
/// Prevents the kettle's single-connection HTTP server from being overwhelmed.
actor AsyncQueue {
    private var current: Task<Void, Never>?

    func enqueue<T>(_ operation: @escaping () async throws -> T) async throws -> T {
        // Wait for any current task to finish
        if let current {
            _ = await current.result
        }

        let task = Task<T, Error> {
            try await operation()
        }

        // Track as a void task for sequencing
        current = Task {
            _ = try? await task.value
        }

        return try await task.value
    }
}
