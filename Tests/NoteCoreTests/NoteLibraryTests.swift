import Darwin
import Foundation
import NoteCore
import Testing

@MainActor
struct NoteLibraryTests {
    private let p = Placement(display: "external", x: 0.4, y: 0.7)

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    @Test func editsCompletionAndRestorationPersist() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var lib: NoteLibrary? = try NoteLibrary(directory: folder)
        try lib?.add(text: "  记得带伞\n", at: p)
        let id = try #require(lib?.notes.first?.id)
        try lib?.edit(id, text: "看展\n带速写本")
        let moved = Placement(display: "other", x: 0.21, y: 0.01)
        try lib?.move(id, to: moved)
        let completed = Date(timeIntervalSince1970: 150)
        try lib?.complete(id, at: completed)
        try lib?.complete(id)
        #expect(lib?.notes.first?.completedAt == completed)
        lib = nil
        let reopened = try NoteLibrary(directory: folder)
        #expect(reopened.notes.first?.completedAt == completed)
        try reopened.restore(id)
        #expect(reopened.notes.first?.placement == moved)
        #expect(reopened.notes.first?.text == "看展\n带速写本")
        #expect(reopened.notes.first?.completedAt == nil)
    }

    @Test func permanentDeletionIsLimitedToCompletedNotesAndSurvivesReopen() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let active = Note(text: "保留", placement: p)
        let archived = Note(text: "删除", placement: p)
        do {
            let library = try NoteLibrary(directory: folder) { [active, archived] }
            try library.complete(archived.id)
            try library.restore(archived.id)
            #expect(throws: LibraryError.notCompleted) { try library.deleteCompleted(archived.id) }
            try library.complete(archived.id)
            try library.deleteCompleted(archived.id)
            try library.deleteCompleted(archived.id)
            #expect(library.notes == [active])
        }
        #expect(try NoteLibrary(directory: folder).notes == [active])
    }

    @Test func updatedAtTracksSavedTaskChanges() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = Note(text: "first", placement: p, createdAt: Date(timeIntervalSince1970: 123))
        let id = original.id
        let restoredAt: Date?
        do {
            let library = try NoteLibrary(directory: folder) { [original] }
            #expect(original.updatedAt == original.createdAt)
            let newNote = try library.add(text: "second", at: p)
            #expect(newNote.updatedAt == newNote.createdAt)
            try library.edit(id, text: "edited")
            let editedAt = try #require(library.notes[0].updatedAt)
            #expect(editedAt > original.createdAt)
            try library.edit(id, text: "  edited ")
            try library.move(id, to: Placement(display: "main", x: 0.2, y: 0.3))
            try library.restore(id)
            #expect(library.notes[0].updatedAt == editedAt)
            let finished = try library.complete(id)
            #expect(finished.updatedAt == finished.completedAt)
            #expect(try library.complete(id, at: .distantFuture) == finished)
            try library.restore(id)
            restoredAt = library.notes[0].updatedAt
            #expect(try #require(restoredAt) >= #require(finished.updatedAt))
        }
        let saved = try NoteLibrary(directory: folder).notes[0]
        #expect(saved.createdAt == original.createdAt)
        #expect(saved.updatedAt == restoredAt)
        #expect(saved.completedAt == nil)
    }

    @Test func historicalInksRoundTripWithoutAStyleMigration() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("notes.json")
        let oldInks = ["carbon", "petrol", "automatic", "chalk"]
        let ids = oldInks.map { _ in UUID() }
        let records: [[String: Any]] = zip(ids, oldInks).map { id, ink in
            [
                "id": id.uuidString, "text": "已有便签", "ink": ink,
                "placement": ["display": "external", "x": 0.4, "y": 0.7],
                "createdAt": 1, "completedAt": 2,
            ]
        }
        let oldData = try JSONSerialization.data(withJSONObject: ["version": 1, "notes": records])
        try oldData.write(to: file)
        let library = try NoteLibrary(directory: folder)
        #expect(try Data(contentsOf: file) == oldData)
        #expect(library.notes.allSatisfy { $0.completedAt != nil && $0.placement == p })
        #expect(library.notes.allSatisfy { $0.updatedAt == nil })
        #expect(library.notes.allSatisfy { $0.fontSize == nil && $0.manualSize == nil })
        try library.move(ids[1], to: Placement(display: "main", x: 0.2, y: 0.3))
        #expect(library.notes[1].updatedAt == nil)
        try library.restore(ids[0])
        try library.edit(ids[0], text: "恢复后的便签")
        try library.add(text: "新便签", at: p)
        let stored = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let saved = try #require(stored["notes"] as? [[String: Any]])
        #expect(saved.compactMap { $0["ink"] as? String } == oldInks + ["chalk"])
        #expect(library.notes[0].completedAt == nil)
        #expect(saved[0]["updatedAt"] as? Double != nil)
        #expect(saved[1]["updatedAt"] == nil)
        #expect(library.notes[1].completedAt != nil)
    }

    @Test func noteSizingPersistsAndResetsIndependently() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = Note(text: "清单", placement: p)
        let size = CGSize(width: 320, height: 480)
        let moved = Placement(display: "main", x: 0.1, y: 0.2)
        try autoreleasepool {
            let library = try NoteLibrary(directory: folder) { [original] }
            try library.setFontSize(.standard, for: original.id)
            try library.resize(original.id, to: size, at: moved)
            #expect(library.notes[0].updatedAt == original.updatedAt)
            try library.edit(original.id, text: "清单\n一\n二")
            try library.complete(original.id)
        }
        let library = try NoteLibrary(directory: folder)
        try library.restore(original.id)
        #expect(library.notes[0].fontSize == .standard)
        #expect(library.notes[0].manualSize == size)
        #expect(library.notes[0].placement == moved)
        try library.setFontSize(nil, for: original.id)
        #expect(library.notes[0].fontSize == nil && library.notes[0].manualSize == size)
        try library.setFontSize(.large, for: original.id)
        try library.resize(original.id, to: nil, at: p)
        #expect(library.notes[0].fontSize == .large && library.notes[0].manualSize == nil)
        // A failed geometry write must never publish only the new position or only the new size.
        let file = folder.appendingPathComponent("notes.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try library.resize(original.id, to: size, at: moved) }
        #expect(library.notes[0].manualSize == nil && library.notes[0].placement == p)
    }

    @Test func cannotOverwriteCorruptOrFutureFiles() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for input in ["invalid", #"{"version":2,"notes":[]}"#, #"{"version":1,"notes":[{}]}"#] {
            let file = folder.appendingPathComponent("notes.json")
            try Data(input.utf8).write(to: file)
            #expect(throws: (any Error).self) { try NoteLibrary(directory: folder) }
            #expect(try Data(contentsOf: file) == Data(input.utf8))
        }
    }

    @Test func invalidSavedSizesLeaveTheOriginalArchiveIntact() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        do { _ = try NoteLibrary(directory: folder) { [Note(text: "归档", placement: p)] } }
        let file = folder.appendingPathComponent("notes.json")
        var document = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var notes = try #require(document["notes"] as? [[String: Any]])
        for size in [[0, 0], [-1, 200]] {
            notes[0]["manualSize"] = size
            document["notes"] = notes
            let data = try JSONSerialization.data(withJSONObject: document)
            try data.write(to: file)
            #expect(throws: LibraryError.invalidData) { try NoteLibrary(directory: folder) }
            #expect(try Data(contentsOf: file) == data)
        }
    }

    @Test func lockedLibraryAndFailedWriteDoNotPublishChanges() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let lib = try NoteLibrary(directory: folder)
        #expect(throws: LibraryError.alreadyOpen) { try NoteLibrary(directory: folder) }
        var events = 0
        lib.onChange = { events += 1 }
        #expect(throws: LibraryError.emptyNote) { try lib.add(text: "  \n", at: p) }
        // Turn the destination into a directory to force atomic replacement to fail.
        let file = folder.appendingPathComponent("notes.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try lib.add(text: "test", at: p) }
        #expect(lib.notes.isEmpty)
        #expect(events == 0)
    }

    @Test func existingEmptyLibraryStaysEmpty() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"version":1,"notes":[]}"#.utf8).write(to: folder.appendingPathComponent("notes.json"))
        let lib = try NoteLibrary(directory: folder) { [Note(text: "示例", placement: p)] }
        #expect(lib.notes.isEmpty)
    }

    @Test func closingLibraryReleasesLockWhileChildIsRunning() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var library: NoteLibrary? = try NoteLibrary(directory: folder)
        var pid: pid_t = 0
        var arguments = [strdup("/bin/sleep"), strdup("30"), nil]
        defer { for argument in arguments { free(argument) } }
        var environment: [UnsafeMutablePointer<CChar>?] = [nil]
        let status = posix_spawn(&pid, "/bin/sleep", nil, nil, &arguments, &environment)
        try #require(status == 0)
        defer {
            kill(pid, SIGTERM)
            waitpid(pid, nil, 0)
        }
        withExtendedLifetime(library) {}
        library = nil
        #expect(try NoteLibrary(directory: folder).notes.isEmpty)
    }
}
