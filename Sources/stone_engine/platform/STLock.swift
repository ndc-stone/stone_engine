/*
STLock.swift

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#if canImport(Darwin)
import Foundation
#else
import FoundationEssentials
#if canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#endif
#endif

// A readers-writer lock for state the engine shares across contexts.
//
// A context is used from one thread, but contexts on different threads can
// reach the same process-wide cache, and that cache is kept behind one of
// these: any number of threads may read it at once, and one at a time may
// change it. It is a pthread lock on every platform, as Foundation's locks
// are not in FoundationEssentials. WebAssembly runs the engine on one thread,
// and has no threads to lock against
#if os(WASI)
final class STLock: @unchecked Sendable {
    func withReadLock<Result>(_ body: () throws -> Result) rethrows -> Result { try body() }
    func withLock<Result>(_ body: () throws -> Result) rethrows -> Result { try body() }
}
#else
final class STLock: @unchecked Sendable {
    private let rwlock: UnsafeMutablePointer<pthread_rwlock_t>

    init() {
        rwlock = .allocate(capacity: 1)
        rwlock.initialize(to: pthread_rwlock_t())
        pthread_rwlock_init(rwlock, nil)
    }

    deinit {
        pthread_rwlock_destroy(rwlock)
        rwlock.deinitialize(count: 1)
        rwlock.deallocate()
    }

    // Runs `body` while no thread is changing the state
    func withReadLock<Result>(_ body: () throws -> Result) rethrows -> Result {
        pthread_rwlock_rdlock(rwlock)
        defer { pthread_rwlock_unlock(rwlock) }
        return try body()
    }

    // Runs `body` as the only thread reading or changing the state
    func withLock<Result>(_ body: () throws -> Result) rethrows -> Result {
        pthread_rwlock_wrlock(rwlock)
        defer { pthread_rwlock_unlock(rwlock) }
        return try body()
    }
}
#endif
