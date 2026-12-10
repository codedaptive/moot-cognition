import Foundation

public extension GeniusLocusKit {
    func matrixRefreshStatus(_ handle: EstateHandle) async throws -> MatrixRefreshStatus {
        try await matrixWorker(for: handle).status()
    }
}
