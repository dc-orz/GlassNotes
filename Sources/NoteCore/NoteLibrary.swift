import Darwin
import Foundation

public enum LibraryError: LocalizedError {
    case alreadyOpen, unknownVersion, invalidData, missingNote, emptyNote, notCompleted
    public var errorDescription: String? {
        switch self {
        case .alreadyOpen: "这份便签库已在另一个进程中打开。"
        case .unknownVersion: "这份便签库来自更新的版本，请用新版 GlassNotes打开。"
        case .invalidData: "无法读取便签库。原文件已保留，可从备份恢复。"
        case .missingNote: "这张便签已不存在，请重新打开。"
        case .notCompleted: "这张便签已回到桌面，只能永久删除已完成的便签。"
        case .emptyNote: "请先写一点内容。"
        }
    }
}

@MainActor public final class NoteLibrary {
    private struct Document: Codable {
        var version = 1
        var notes: [Note]
    }

    public private(set) var notes: [Note]
    public var onChange: (() -> Void)?
    private let file: URL
    private let lock: LibraryLock

    public init(directory: URL, initial: () -> [Note] = { [] }) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("notes.json")
        lock = try LibraryLock(at: directory.appendingPathComponent("library.lock"))
        if FileManager.default.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            struct Header: Decodable { let version: Int }
            guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
                throw LibraryError.invalidData
            }
            guard header.version == 1 else { throw LibraryError.unknownVersion }
            guard let doc = try? JSONDecoder().decode(Document.self, from: data),
                Set(doc.notes.map(\.id)).count == doc.notes.count,
                doc.notes.allSatisfy({ Self.isValidSize($0.manualSize) })
            else { throw LibraryError.invalidData }
            notes = doc.notes
        } else {
            notes = initial()
            try Self.write(notes, to: file)
        }
    }

    @discardableResult public func add(text: String, at position: Placement) throws -> Note {
        let note = Note(text: try Self.content(text), placement: position)
        try commit(notes + [note])
        return note
    }

    public func edit(_ id: UUID, text: String) throws {
        let text = try Self.content(text)
        try update(id, modifiedAt: .now) { $0.text = text }
    }

    public func move(_ id: UUID, to position: Placement) throws {
        try update(id) { $0.placement = position }
    }

    public func setFontSize(_ size: NoteFontSize?, for id: UUID) throws {
        try update(id) { $0.fontSize = size }
    }

    public func resize(_ id: UUID, to size: CGSize?, at placement: Placement) throws {
        guard Self.isValidSize(size) else { throw LibraryError.invalidData }
        try update(id) {
            $0.manualSize = size
            $0.placement = placement
        }
    }

    private static func isValidSize(_ size: CGSize?) -> Bool {
        guard let size else { return true }
        return size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    @discardableResult public func complete(_ id: UUID, at date: Date = .now) throws -> Note {
        try update(id, modifiedAt: date) { if $0.completedAt == nil { $0.completedAt = date } }
    }

    public func restore(_ id: UUID) throws { try update(id, modifiedAt: .now) { $0.completedAt = nil } }

    public func deleteCompleted(_ id: UUID) throws {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].completedAt != nil else { throw LibraryError.notCompleted }
        var next = notes
        next.remove(at: index)
        try commit(next)
    }

    @discardableResult
    private func update(_ id: UUID, modifiedAt: Date? = nil, change: (inout Note) -> Void) throws -> Note {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { throw LibraryError.missingNote }
        var next = notes
        change(&next[index])
        guard next[index] != notes[index] else { return notes[index] }
        if let modifiedAt { next[index].updatedAt = modifiedAt }
        let updated = next[index]
        try commit(next)
        return updated
    }

    private static func content(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LibraryError.emptyNote }
        return trimmed
    }

    private func commit(_ next: [Note]) throws {
        try Self.write(next, to: file)
        notes = next
        onChange?()
    }

    private static func write(_ notes: [Note], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Document(notes: notes)).write(to: url, options: .atomic)
    }
}

/// Own the lock for exactly the lifetime of the library, including failed initialization.
private final class LibraryLock {
    let descriptor: Int32

    init(at url: URL) throws {
        let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            close(fd)
            if code == EWOULDBLOCK { throw LibraryError.alreadyOpen }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        descriptor = fd
    }

    deinit {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
