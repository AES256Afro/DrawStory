import Foundation

public enum DeliveryError: Error, LocalizedError, Equatable {
    case notAFolder(name: String)
    case incomplete(name: String)

    public var errorDescription: String? {
        switch self {
        case .notAFolder(let name): return "\"\(name)\" is not a folder that can be written to. It may have been moved or deleted."
        case .incomplete(let name): return "\"\(name)\" did not arrive there in full."
        }
    }
}

/// Puts a finished export into a folder the person picked in Files: iCloud Drive, another app's storage, a server.
/// Nothing in that folder is ever replaced.
///
/// The caller holds the folder's permission while these run (`startAccessingSecurityScopedResource`).
public enum ExportDelivery {
    /// A file with this name in `folder` that does not exist yet: "Title.mp4", then "Title 2.mp4".
    public static func freeURL(named name: String, in folder: URL) -> URL {
        let fm = FileManager.default
        let fileExtension = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var candidate = folder.appendingPathComponent(name)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(fileExtension.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(fileExtension)")
            counter += 1
        }
        return candidate
    }

    /// Copies `file` into `folder` and returns the copy. The file itself stays where it is.
    @discardableResult
    public static func copy(_ file: URL, into folder: URL) throws -> URL {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw DeliveryError.notAFolder(name: folder.lastPathComponent)
        }
        let target = freeURL(named: file.lastPathComponent, in: folder)
        try FileManager.default.copyItem(at: file, to: target)
        return target
    }

    /// Moves `file` into `folder` and returns where it is now.
    ///
    /// A plain move can fail between two storage providers, and a failed one can leave half a file.
    /// So the file is copied, the copy's size is compared, and only then the original is removed.
    @discardableResult
    public static func move(_ file: URL, into folder: URL) throws -> URL {
        let target = try copy(file, into: folder)
        guard let made = size(of: target), made == size(of: file) else {
            try? FileManager.default.removeItem(at: target)
            throw DeliveryError.incomplete(name: file.lastPathComponent)
        }
        try? FileManager.default.removeItem(at: file)
        return target
    }

    private static func size(of file: URL) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.intValue
    }
}
