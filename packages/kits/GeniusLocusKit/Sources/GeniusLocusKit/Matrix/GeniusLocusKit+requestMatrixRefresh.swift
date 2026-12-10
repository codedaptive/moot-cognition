import Foundation

public extension GeniusLocusKit {
    @discardableResult
    func requestMatrixRefresh(_ handle: EstateHandle, now: Date,
                              frozen: Bool = false, limits: MatrixRefreshLimits = .init()) async throws -> MatrixRefreshDisposition {
        let worker = try matrixWorker(for: handle)
        return try await worker.request(now: now, frozen: frozen || matrixFrozenHandles.contains(handle), limits: limits) { [weak self, weak worker] tier in
            guard let self, let worker else { return }
            await self.acceptMatrixRefresh(tier, worker: worker, handle: handle)
        }
    }
}
