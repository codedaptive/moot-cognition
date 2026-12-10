// EstateCatalogTests+Registry.swift
// EstateCatalogTests: frozen opens, loading the catalog and the register, relocate, rename, activate and remove operations (suite declared in EstateCatalogTests.swift).

import Foundation
import MootProductIdentity
import Testing
@testable import GeniusLocusKit
@_spi(Testing) import GeniusLocusKit

extension EstateCatalogTests {
    /// A frozen open with no catalog file returns the default catalog in
    /// memory and writes nothing: the configuration directory stays empty,
    /// and one that does not exist is not created. The catalog it returns is
    /// the one `create()` writes.
    @Test func openFrozenOnADirectoryWithNoCatalogWritesNothing() throws {
        try withConfiguration { data in
            let frozen = try EstateCatalog.openFrozen()
            #expect(frozen.records.count == 1)
            #expect(frozen.active.name == EstateCatalog.defaultName)
            #expect(frozen.active.kind == .registered)
            #expect(frozen.defaultLocation == EstateCatalog.initialDefaultLocation)
            #expect(frozen.active.directory == frozen.directory(forBareName: EstateCatalog.defaultName))
            #expect(!FileManager.default.fileExists(atPath: EstateCatalog.catalogURL.path), "the frozen open wrote the catalog file")
            #expect(try listing(data).isEmpty, "the frozen open wrote into the configuration directory")
            #expect(try EstateCatalog.create() == frozen)
        }
        let parent = try scratch()
        defer { try? FileManager.default.removeItem(at: parent) }
        let absent = parent.appendingPathComponent("absent", isDirectory: true)
        try EstateCatalog.$scopedConfigurationDirectory.withValue(absent) {
            let frozen = try EstateCatalog.openFrozen()
            #expect(frozen.active.directory.path == absent.appendingPathComponent("databases/default").path)
            #expect(!FileManager.default.fileExists(atPath: absent.path), "the frozen open created the configuration directory")
        }
    }

    /// A frozen selecting open selects exactly as `open(selecting:)` does and
    /// writes nothing. With no catalog file: a transient path attaches in
    /// memory and nothing appears on disk, and a bare unregistered name is
    /// refused. With a catalog file: a registered name and a registered
    /// record's directory select the registered record (S-139), any other
    /// path attaches a transient, a bare unregistered name is refused, and
    /// the file's bytes and modification date are unchanged.
    @Test func openFrozenSelectingSelectsAsOpenSelectingAndWritesNothing() throws {
        try withConfiguration { data in
            let scratch7 = data.appendingPathComponent("elsewhere/scratch7", isDirectory: true)
            let attached = try EstateCatalog.openFrozen(selecting: scratch7.path)
            #expect(attached.active.name == "scratch7" && attached.active.kind == .transient)
            #expect(attached.active.directory.path == scratch7.path)
            #expect(attached.records.map(\.name) == ["scratch7", "default"])
            #expect(throws: EstateCatalogError.unregisteredWithoutPath("nowhere")) {
                _ = try EstateCatalog.openFrozen(selecting: "nowhere")
            }
            #expect(try listing(data).isEmpty, "the frozen selecting open wrote into the configuration directory")

            let research = data.appendingPathComponent("volumes/research", isDirectory: true)
            var catalog = try EstateCatalog.create()
            try catalog.register(name: "research", directory: research)
            let url = EstateCatalog.catalogURL
            let bytes = try Data(contentsOf: url)
            let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
            let before = try listing(data)

            #expect(try EstateCatalog.openFrozen() == EstateCatalog.load())
            for value in ["research", research.path] {
                let selected = try EstateCatalog.openFrozen(selecting: value)
                #expect(selected.active.name == "research" && selected.active.kind == .registered)
                #expect(try selected == EstateCatalog.open(selecting: value))
            }
            let transient = try EstateCatalog.openFrozen(selecting: scratch7.path)
            #expect(transient.active.kind == .transient)
            #expect(transient.records.map(\.name) == ["scratch7", "default", "research"])
            #expect(throws: EstateCatalogError.unregisteredWithoutPath("nowhere")) {
                _ = try EstateCatalog.openFrozen(selecting: "nowhere")
            }

            #expect(try Data(contentsOf: url) == bytes, "the catalog file's bytes changed")
            #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date == modified,
                    "the catalog file was rewritten")
            #expect(try listing(data) == before)
        }
    }

    @Test func loadReadsTheDefaultLocationAndAbsolutePaths() throws {
        try withConfiguration { data in
            let external = try scratch()
            defer { try? FileManager.default.removeItem(at: external) }
            let json = """
            {"version": 1, "defaultLocation": "/Volumes/moot/databases", "estates": [
              {"name": "research", "path": "\(external.path)"},
              {"name": "default", "path": "/Volumes/moot/databases/default"}
            ]}
            """
            try json.write(to: EstateCatalog.catalogURL, atomically: true, encoding: .utf8)
            let catalog = try EstateCatalog.load()
            #expect(catalog.records.map(\.name) == ["research", "default"])
            #expect(catalog.active.name == "research")                       // index zero is active, whatever its name
            #expect(catalog.active.directory == external.standardizedFileURL)
            #expect(catalog.defaultLocation == URL(fileURLWithPath: "/Volumes/moot/databases", isDirectory: true))
            #expect(catalog.record(named: "default")?.directory == URL(fileURLWithPath: "/Volumes/moot/databases/default", isDirectory: true))
            #expect(catalog.directory(forBareName: "x") == URL(fileURLWithPath: "/Volumes/moot/databases/x", isDirectory: true))
            #expect(catalog.record(named: "nope") == nil)
        }
    }

    @Test func loadRefusesMissingUnreadableAndEmpty() throws {
        try withConfiguration { data in
            let url = EstateCatalog.catalogURL
            var thrown: EstateCatalogError?
            do { _ = try EstateCatalog.load() } catch let e as EstateCatalogError { thrown = e }
            guard case .unreadableCatalog? = thrown else { Issue.record("missing file: \(String(describing: thrown))"); return }
            try "not json".write(to: url, atomically: true, encoding: .utf8)
            thrown = nil
            do { _ = try EstateCatalog.load() } catch let e as EstateCatalogError { thrown = e }
            guard case .unreadableCatalog? = thrown else { Issue.record("bad json: \(String(describing: thrown))"); return }
            try #"{"version": 1, "defaultLocation": "/d", "estates": []}"#.write(to: url, atomically: true, encoding: .utf8)
            #expect(throws: EstateCatalogError.emptyCatalog(url: url)) { try EstateCatalog.load() }
            try #"{"version": 1, "defaultLocation": "relative/x", "estates": [{"name": "default", "path": "/x"}]}"#.write(to: url, atomically: true, encoding: .utf8)
            thrown = nil
            do { _ = try EstateCatalog.load() } catch let e as EstateCatalogError { thrown = e }
            guard case .unreadableCatalog? = thrown else { Issue.record("relative default: \(String(describing: thrown))"); return }
            try #"{"version": 99, "defaultLocation": "/d", "estates": [{"name": "default", "path": "/x"}]}"#.write(to: url, atomically: true, encoding: .utf8)
            thrown = nil
            do { _ = try EstateCatalog.load() } catch let e as EstateCatalogError { thrown = e }
            guard case .unreadableCatalog? = thrown else { Issue.record("version: \(String(describing: thrown))"); return }
        }
    }

    @Test func registerAppendsAndSaves() throws {
        try withConfiguration { data in
            var catalog = try EstateCatalog.create()
            let external = URL(fileURLWithPath: "/Volumes/work/moot/research", isDirectory: true)
            try catalog.register(name: "research", directory: external)
            #expect(catalog.records.map(\.name) == ["default", "research"])
            #expect(catalog.active.name == "default")
            #expect(try fileEntries(data) == [.init(name: "default", path: catalog.directory(forBareName: "default").path),
                                              .init(name: "research", path: "/Volumes/work/moot/research")])
            #expect(try EstateCatalog.load() == catalog)
            #expect(throws: EstateCatalogError.duplicateName("research")) {
                try catalog.register(name: "research", directory: external)
            }
            for bad in ["", ".", "..", "a/b", "a\\b"] {
                #expect(throws: EstateCatalogError.invalidName(bad)) { try catalog.register(name: bad, directory: external) }
            }
            #expect(catalog.records.count == 2)
        }
    }

    @Test func relocateRenameActivateRemoveEachSave() throws {
        try withConfiguration { data in
            var catalog = try EstateCatalog.create()
            try catalog.register(name: "research", directory: data.appendingPathComponent("databases/research"))

            let moved = URL(fileURLWithPath: "/Volumes/big/research", isDirectory: true)
            try catalog.relocate(name: "research", to: moved)
            #expect(try EstateCatalog.load().record(named: "research")?.directory == moved)
            #expect(throws: EstateCatalogError.unknownName("nope")) { try catalog.relocate(name: "nope", to: moved) }

            try catalog.rename("research", to: "lab")
            #expect(try EstateCatalog.load().records.map(\.name) == ["default", "lab"])
            #expect(catalog.record(named: "lab")?.directory == moved)
            #expect(throws: EstateCatalogError.duplicateName("default")) { try catalog.rename("lab", to: "default") }
            #expect(throws: EstateCatalogError.invalidName("a/b")) { try catalog.rename("lab", to: "a/b") }
            #expect(throws: EstateCatalogError.unknownName("nope")) { try catalog.rename("nope", to: "x") }

            try catalog.activate(name: "lab")
            #expect(try EstateCatalog.load().active.name == "lab")
            #expect(catalog.records.map(\.name) == ["lab", "default"])
            #expect(throws: EstateCatalogError.unknownName("nope")) { try catalog.activate(name: "nope") }

            try catalog.remove(name: "default")
            #expect(try EstateCatalog.load().records.map(\.name) == ["lab"])
            #expect(throws: EstateCatalogError.unknownName("default")) { try catalog.remove(name: "default") }
        }
    }

    @Test func removeRefusesTheActiveRecord() throws {
        try withConfiguration { data in
            var catalog = try EstateCatalog.create()
            #expect(throws: EstateCatalogError.cannotRemoveActive("default")) { try catalog.remove(name: "default") }
            #expect(catalog.records.count == 1)
        }
    }
}
