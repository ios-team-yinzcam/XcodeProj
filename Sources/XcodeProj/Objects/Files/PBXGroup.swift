import Foundation
import PathKit

public class PBXGroup: PBXFileElement {
    // MARK: - Attributes

    /// Group children references.
    var childrenReferences: [PBXObjectReference]

    /// Group children.
    public var children: [PBXFileElement] {
        set {
            childrenReferences = newValue.references()
        }
        get {
            childrenReferences.objects()
        }
    }

    // MARK: - Init

    /// Initializes the group with its attributes.
    ///
    /// - Parameters:
    ///   - children: group children.
    ///   - sourceTree: group source tree.
    ///   - name: group name.
    ///   - path: group relative path from `sourceTree`, if different than `name`.
    ///   - includeInIndex: should the IDE index the files in the group?
    ///   - wrapsLines: should the IDE wrap lines for files in the group?
    ///   - usesTabs: group uses tabs.
    ///   - indentWidth: the number of positions to indent blocks of code
    ///   - tabWidth: the visual width of tab characters
    public init(children: [PBXFileElement] = [],
                sourceTree: PBXSourceTree? = nil,
                name: String? = nil,
                path: String? = nil,
                includeInIndex: Bool? = nil,
                wrapsLines: Bool? = nil,
                usesTabs: Bool? = nil,
                indentWidth: UInt? = nil,
                tabWidth: UInt? = nil) {
        childrenReferences = children.references()
        super.init(sourceTree: sourceTree,
                   path: path,
                   name: name,
                   includeInIndex: includeInIndex,
                   usesTabs: usesTabs,
                   indentWidth: indentWidth,
                   tabWidth: tabWidth,
                   wrapsLines: wrapsLines)
    }

    // MARK: - Decodable

    fileprivate enum CodingKeys: String, CodingKey {
        case children
    }

    public required init(from decoder: Decoder) throws {
        let objects = decoder.context.objects
        let objectReferenceRepository = decoder.context.objectReferenceRepository
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let childrenReferences: [String] = try (container.decodeIfPresent(.children)) ?? []
        self.childrenReferences = childrenReferences.map { objectReferenceRepository.getOrCreate(reference: $0, objects: objects) }
        try super.init(from: decoder)
    }

    // MARK: - PlistSerializable

    override func plistKeyAndValue(proj: PBXProj, reference: String) throws -> (key: CommentedString, value: PlistValue) {
        var dictionary: [CommentedString: PlistValue] = try super.plistKeyAndValue(proj: proj, reference: reference).value.dictionary ?? [:]
        dictionary["isa"] = .string(CommentedString(type(of: self).isa))
        dictionary["children"] = .array(childrenReferences.map { fileReference -> PlistValue in
            let fileElement: PBXFileElement? = fileReference.getObject()
            return .string(CommentedString(fileReference.value, comment: fileElement?.fileName()))
        })

        return (key: CommentedString(reference,
                                     comment: name ?? path),
                value: .dictionary(dictionary))
    }

    override func isEqual(to object: Any?) -> Bool {
        guard let rhs = object as? PBXGroup else { return false }
        return isEqual(to: rhs)
    }
}

// MARK: - Helpers

/// Options passed when adding new groups.
public struct GroupAddingOptions: OptionSet, Sendable {
    /// Raw value.
    public let rawValue: Int

    /// Initializes the options with the raw value.
    ///
    /// - Parameter rawValue: raw value.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Create group without reference to folder
    public static let withoutFolder = GroupAddingOptions(rawValue: 1 << 0)
}

public extension PBXGroup {
    /// Returns group with the given name contained in the given parent group.
    ///
    /// - Parameter groupName: group name.
    /// - Returns: group with the given name contained in the given parent group.
    func group(named name: String) -> PBXGroup? {
        childrenReferences
            .objects()
            .first(where: { $0.name == name })
    }

    /// Returns group with the given path contained in the given parent group.
    ///
    /// - Parameter path: path name.
    /// - Returns: group with the given path contained in the given parent group.
    func group(with path: String) -> PBXGroup? {
        childrenReferences
            .objects()
            .first(where: { ($0 as? PBXFileElement)?.path == path }) as? PBXGroup
    }

    /// Returns the synchronized root group with the given name contained in the given parent group.
    ///
    /// - Parameter groupName: group name.
    /// - Returns: the synchronized root group with the given name contained in the given parent group.
    func synchronizedRootGroup(named name: String) -> PBXFileSystemSynchronizedRootGroup? {
        childrenReferences
            .objects()
            .first(where: { $0.name == name })
    }

    /// Returns the file in the group with the given name.
    ///
    /// - Parameter name: file name.
    /// - Returns: file with the given name contained in the given parent group.
    func file(named name: String) -> PBXFileReference? {
        childrenReferences
            .objects()
            .first(where: { $0.name == name })
    }

    /// Creates a group with the given name and returns it.
    ///
    /// - Parameters:
    ///   - groupName: group name.
    ///   - options: creation options.
    /// - Returns: created groups.
    @discardableResult
    func addGroup(named groupName: String, options: GroupAddingOptions = []) throws -> [PBXGroup] {
        let objects = try objects()
        return groupName.components(separatedBy: "/").reduce(into: [PBXGroup]()) { groups, name in
            let group = groups.last ?? self
            let newGroup = PBXGroup(children: [], sourceTree: .group, name: name, path: options.contains(.withoutFolder) ? nil : name)
            newGroup.parent = group
            group.childrenReferences.append(newGroup.reference)
            objects.add(object: newGroup)
            groups.append(newGroup)
        }
    }

    /// Creates a variant group with the given name and returns it.
    ///
    /// - Parameters:
    ///   - groupName: group name.
    /// - Returns: created groups.
    @discardableResult
    func addVariantGroup(named groupName: String) throws -> [PBXVariantGroup] {
        let objects = try objects()

        return groupName.components(separatedBy: "/").reduce(into: [PBXVariantGroup]()) { groups, name in
            let group = groups.last ?? self
            let newGroup = PBXVariantGroup(children: [], sourceTree: .group, name: name)
            newGroup.parent = self
            group.childrenReferences.append(newGroup.reference)
            objects.add(object: newGroup)
            groups.append(newGroup)
        }
    }

    /// Adds file at the give path to the project or returns existing file and its reference.
    ///
    /// - Parameters:
    ///   - filePath: path to the file.
    ///   - sourceTree: file sourceTree, default is `.group`.
    ///   - sourceRoot: path to project's source root.
    ///   - override: flag to enable overriding of existing file references, default is `true`.
    ///   - validatePresence: flag to validate the existence of the file in the file system, default is `true`.
    /// - Returns: new or existing file and its reference.
    @discardableResult
    func addFile(
        at filePath: Path,
        sourceTree: PBXSourceTree = .group,
        sourceRoot: Path,
        override: Bool = true,
        validatePresence: Bool = true
    ) throws -> PBXFileReference {
        let projectObjects = try objects()
        return try addFileElement(
            at: filePath,
            sourceTree: sourceTree,
            sourceRoot: sourceRoot,
            override: override,
            validatePresence: validatePresence,
            existing: projectObjects.fileReferences,
            projectObjects: projectObjects
        ) { path in
            PBXFileReference(
                sourceTree: sourceTree,
                name: filePath.lastComponent,
                explicitFileType: filePath.extension.flatMap(Xcode.filetype),
                lastKnownFileType: filePath.extension.flatMap(Xcode.filetype),
                path: path
            )
        }
    }
  
    /// Adds a synchronized group at the give path to the project or returns existing synchronized group and its reference.
    ///
    /// - Parameters:
    ///   - filePath: path to the folder.
    ///   - sourceTree: file sourceTree, default is `.group`.
    ///   - sourceRoot: path to project's source root.
    ///   - override: flag to enable overriding of existing synchronized groups, default is `true`.
    ///   - validatePresence: flag to validate the existence of the file in the file system, default is `true`.
    /// - Returns: new or existing synchronized group and its reference.
    @discardableResult
    func addFileSystemSynchronizedRootGroup(
        at filePath: Path,
        sourceTree: PBXSourceTree = .group,
        sourceRoot: Path,
        override: Bool = true,
        validatePresence: Bool = true,
        explicitFileTypes: [String: String] = [:],
        exceptions: [PBXFileSystemSynchronizedExceptionSet] = [],
        explicitFolders: [String] = []
    ) throws -> PBXFileSystemSynchronizedRootGroup {
        let projectObjects = try objects()
        return try addFileElement(
            at: filePath,
            sourceTree: sourceTree,
            sourceRoot: sourceRoot,
            override: override,
            validatePresence: validatePresence,
            existing: projectObjects.fileSystemSynchronizedRootGroups,
            projectObjects: projectObjects
        ) { path in
            PBXFileSystemSynchronizedRootGroup(
                sourceTree: sourceTree,
                path: path,
                name: filePath.lastComponent,
                explicitFileTypes: explicitFileTypes,
                exceptions: exceptions,
                explicitFolders: explicitFolders
            )
        }
    }
}

private extension PBXGroup {
    func addFileElement<T: PBXFileElement>(
        at filePath: Path,
        sourceTree: PBXSourceTree,
        sourceRoot: Path,
        override: Bool,
        validatePresence: Bool,
        existing: [PBXObjectReference: T],
        projectObjects: PBXObjects,
        create: (_ path: String?) -> T
    ) throws -> T {
        if validatePresence, !filePath.exists {
            throw XcodeprojEditingError.unexistingFile(filePath)
        }
        let groupPath = try fullPath(sourceRoot: sourceRoot)

        if override, let existingElement = try existingElement(
            in: existing,
            filePath: filePath,
            sourceRoot: sourceRoot
        ) {
            if !childrenReferences.contains(existingElement.key) {
                existingElement.value.path = groupPath.flatMap { filePath.relative(to: $0) }?.string
                childrenReferences.append(existingElement.key)
            }
            return existingElement.value
        }

        let path = resolvePath(
            for: filePath,
            sourceTree: sourceTree,
            sourceRoot: sourceRoot,
            groupPath: groupPath
        )
        let element = create(path)
        projectObjects.add(object: element)
        element.parent = self
        if !childrenReferences.contains(element.reference) {
            childrenReferences.append(element.reference)
        }
        return element
    }

    func existingElement<T: PBXFileElement>(
        in existing: [PBXObjectReference: T],
        filePath: Path,
        sourceRoot: Path
    ) throws -> (key: PBXObjectReference, value: T)? {
        try existing.first(where: {
            // Optimization: compare lastComponent before fullPath compare
            guard let fileRefPath = $0.value.path else {
                return try filePath == $0.value.fullPath(sourceRoot: sourceRoot)
            }
            let fileRefLastPathComponent = fileRefPath.split(separator: "/").last!
            if filePath.lastComponent == fileRefLastPathComponent {
                return try filePath == $0.value.fullPath(sourceRoot: sourceRoot)
            }
            return false
        })
    }

    func resolvePath(
        for filePath: Path,
        sourceTree: PBXSourceTree,
        sourceRoot: Path,
        groupPath: Path?
    ) -> String? {
        switch sourceTree {
        case .group:
            return groupPath.map { filePath.relative(to: $0) }?.string
        case .sourceRoot:
            return filePath.relative(to: sourceRoot).string
        case .absolute,
             .sdkRoot,
             .developerDir:
            return filePath.string
        default:
            return nil
        }
    }
}
