// FakeUnscripted.swift
//
// The error a test fake throws for a verb no test scripted.

import Foundation

struct FakeUnscripted: Error {
    let verb: String
}
