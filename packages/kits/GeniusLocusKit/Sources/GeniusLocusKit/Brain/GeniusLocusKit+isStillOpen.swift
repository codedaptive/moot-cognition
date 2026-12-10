import SubstrateTypes

extension GeniusLocusKit {
    /// Whether `handle` is still in the registry and still the open whose
    /// span generation was read as `generation` (`isSameOpen`). False once a
    /// close has dropped the registry entry, and after a close and reopen. The
    /// duty producer, the dreaming queue mount and the dreaming HLC seam check
    /// it after an await and before their own queue, clock and mark writes;
    /// each picks its own reaction to a false answer.
    func isStillOpen(_ handle: EstateHandle, since generation: UInt64?) -> Bool {
        registry[handle] != nil && isSameOpen(handle, generation)
    }
}
