import CommonCore

extension Collection {
    @MainActor public func mapConcurrentlyOnMain<R>(
        _ cm: CancellationMode,
        _ transform: @escaping @Sendable @MainActor (Element) async throws -> R,
    ) async throws -> [R] {
        try await withThrowingTaskGroup(of: (Int, MainActorRef<R>).self) { group in
            for (index, item) in enumerated() {
                try checkCancellation(cm)
                group.addTask { @Sendable @MainActor in (index, MainActorRef(try await transform(item))) }
            }
            var result: [R?] = Array(repeating: nil, count: self.count)
            for try await (index, value) in group {
                result[index] = value.value
            }
            try checkCancellation(cm)
            return result.map { $0.orDie() }
        }
    }
}

extension Collection where Index == Int {
    public func get(wrappingIndex: Int) -> Element? { isEmpty ? nil : self[((wrappingIndex % count) + count) % count] }
}
