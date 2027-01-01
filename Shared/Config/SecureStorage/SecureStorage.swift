//
// --------------------------------------------------------------------------
// SecureStorage.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/// Discussion:
/// - This is a wrapper around the keychain so we can store and retrieve values with simple keypath-based syntax.
/// - All settings are stored in a dictionary inside a single keychain item labeled 'com.nuebling.mac-mouse-fix.secure-storage'.
/// - vs storing in config.plist, this has the advantage that the keychain is synced to all the users devices.
/// - It also isn't automatically deleted on uninstall by apps like AppCleaner by FreeMacSoft. This makes it a little more annoying to reset the trial period.
/// - Special entitlements on the mainApp and Helper let both access the same keychain item.
/// - Without the entitlement, the app and helper share a private local plist instead. It does not sync.
/// - See the great Apple documentation for more info:
///     - https://developer.apple.com/documentation/security/keychain_services/keychain_items?language=objc

/// In the same folder as this file, there's `default_secureStorage.plist`. At the time of writing, this is unused. It's never actually installed like the `default_config.plist` is. It serves a note on the structure of the secureStorage.

/// - When to use this?
///     - ... when losing the information could have negative consequences for the user.
///         - E.g. license key.
///         - Note: Currently this isn't that important since our maxNumberOfActivations is very high and most people will be able to retrieve the key from their email if they lose it .
///     - ... when manipulating the information allows you to use the app for free, AND there's no external source of truth like a server (So the value isn't just a cache that gets updated when there's internet)
///         - E.g. daysOfUse counter during trial period
///     - ... when the data shouldn't be deleted after uninstalling MMF
///         - E.g. license key, daysOfUse counter during trial
/// - When __not__ to use this?
///     - In all other cases, just use config to store data. I assume it's faster and it's more accessible to users for debugging or deleting after uninstall.
/// - Do we user __UserDefaults__?
///     - No. config fills the same roll.

/// TODO: Implement cleanup function. See Notes in NSDictionary+Additions.m for details.

import Foundation
import Security

@objc class SecureStorage: NSObject {
    
    /// Surface lvl 2
    
    @objc static func delete(_ keyPath: String){
        set(keyPath, value: nil)
    }
    
    @objc static func getAll() -> NSDictionary? {
        do {
            return try readDict()
        } catch KeychainError.unhandledError(status: errSecMissingEntitlement) {
            do {
                return try LocalStorage.read()
            } catch {
                DDLogError("SecureStorage: failed to read local storage")
                return nil
            }
        } catch {
            return nil
        }
    }

    /// Surface

    @objc static func get(_ keyPath: String) -> Any? {
        return getAll()?.object(forCoolKeyPath: keyPath)
    }

    @objc static func set(_ keyPath: String, value: Any?) {
        let update = { (dict: NSMutableDictionary) in
            dict.setObject((value as! NSObject?), forCoolKeyPath: keyPath)
        }
        do {
            let dict: NSMutableDictionary
            do {
                dict = try readDict().mutableCopy() as! NSMutableDictionary
            } catch KeychainError.itemNotFound {
                try createItem(dict: [:])
                dict = try readDict().mutableCopy() as! NSMutableDictionary
            }
            update(dict)
            try replaceDict(dict)
        } catch KeychainError.unhandledError(status: errSecMissingEntitlement) {
            do {
                try LocalStorage.update(update)
            } catch {
                DDLogError("SecureStorage: failed to write local storage")
            }
        } catch {
            assert(false)
        }
    }

    @objc static var hasLocalStorage: Bool {
        return FileManager.default.fileExists(atPath: LocalStorage.file.path)
    }

    private enum LocalStorage {

        static let directory = Locator.mfApplicationSupportFolderURL()
        static let file = directory.appendingPathComponent("secure-storage.plist")

        static func read() throws -> NSDictionary {
            /// Only a genuinely missing file starts a fresh installation.
            var info = stat()
            guard lstat(file.path, &info) == 0 else {
                if errno == ENOENT { return [:] }
                throw CocoaError(.fileReadUnknown)
            }
            guard (info.st_mode & S_IFMT) == S_IFREG else { throw CocoaError(.fileReadUnknown) }

            /// Never unarchive arbitrary objects from a user-writable file.
            let data = try Data(contentsOf: file)
            guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
                  dict["License"] == nil || dict["License"] is NSDictionary else {
                throw CocoaError(.fileReadCorruptFile)
            }
            if let license = dict["License"] as? NSDictionary, let trial = license["trial"], !(trial is NSDictionary) {
                throw CocoaError(.fileReadCorruptFile)
            }
            return dict
        }

        static func update(_ change: (NSMutableDictionary) -> Void) throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            /// Serialize the entire read-modify-write across both processes. The file inode changes on rename.
            let lock = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard lock >= 0 else { throw CocoaError(.fileReadUnknown) }
            defer { close(lock) }
            guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }

            let dict = try read().mutableCopy() as! NSMutableDictionary
            change(dict)
            let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)

            /// Create the temporary file with owner-only access before writing any licence data.
            let temp = directory.appendingPathComponent(".secure-storage-" + UUID().uuidString)
            let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
            defer {
                close(fd)
                unlink(temp.path)
            }
            let written = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard written == data.count, fsync(fd) == 0, rename(temp.path, file.path) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    /// Core lvl 2
    
    private static func readDict() throws -> NSDictionary {
        
        let data = try readItem()
        
        do {
            
            /// Unarchive data into dict
            ///     I think this is secure since other apps can't write to our keychain item.
            var dict = try SharedUtilitySwift.insecureUnarchive(data: data as Data)
            
            /// Catch wrong type
            ///     For some reason I saw the item be a string at some point, causing a crash, so we guard against that here.
            if let dict = dict as? NSDictionary {

            } else {
                DDLogWarn("The Secure storage item can't be cast to an NSDictionary. It's value is \(dict). Just pretending like it's an empty dict instead.")
                dict = NSDictionary()
            }
                
            /// Return
            return dict as! NSDictionary
            
        } catch {
            assert(false)
            throw KeychainError.invalidItemData
        }
    }
    
    private static func replaceDict(_ dict: NSDictionary) throws {
        
        let data = try NSKeyedArchiver.archivedData(withRootObject: dict, requiringSecureCoding: false)
        try updateItem(data: data as CFData)
    }
    
    private static func createItem(dict: NSDictionary) throws {
        
        let data = try NSKeyedArchiver.archivedData(withRootObject: dict, requiringSecureCoding: false)
        try createItem(data: data as CFData)
    }
    
    /// Core lvl 1
    
    private static func createItem(data: CFData) throws {
        
        /// Note: The docs say to use SecItemAdd() from a background thread since it blocks the calling thread, but it seems fine so far.
        
        var query = baseQuery()
        query[kSecValueData as String] = data
        
        let status = SecItemAdd(query as CFDictionary, nil)

        guard status == errSecSuccess else { throw KeychainError.unhandledError(status: status) }
    }
    
    private static func updateItem(data: CFData) throws {
        
        let query = baseQuery()
        
        let updates = [
            kSecValueData as String: data
        ]
        
        let status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        
        guard status != errSecItemNotFound else { throw KeychainError.itemNotFound }
        guard status == errSecSuccess else { throw KeychainError.unhandledError(status: status) }
    }
    
    /// A synchronizable read may return item-not-found even when the entitlement is missing.
    /// Probe a unique, nonexistent item once. Only an explicit entitlement error enables local storage.
    private static let missingEntitlement: Bool = {
        var query = baseQuery()
        query[kSecAttrLabel as String] = UUID().uuidString
        let updates = [kSecValueData as String: Data()]
        return SecItemUpdate(query as CFDictionary, updates as CFDictionary) == errSecMissingEntitlement
    }()

    private static func readItem() throws -> CFData {
        if missingEntitlement {
            throw KeychainError.unhandledError(status: errSecMissingEntitlement)
        }

        var query = baseQuery()
        query[kSecReturnData as String] = kCFBooleanTrue!
        
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        
        guard status != errSecItemNotFound else { throw KeychainError.itemNotFound }
        guard status == errSecSuccess else { throw KeychainError.unhandledError(status: status) }
        
        guard
            let item = item,
            CFGetTypeID(item) == CFDataGetTypeID()
        else {
            throw KeychainError.invalidItemData
        }
        
        return item as! CFData
    }
    
    /// Core lvl 0
    
    private static let label = "com.nuebling.mac-mouse-fix.secure-storage" /// "MFSecureStorage"
    
    private static func baseQuery() -> [String: Any] {
        
        let query: [String: Any] = [
            kSecAttrSynchronizable as String: kCFBooleanTrue!,
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrLabel as String: label,
        ]
        
        return query
    }
    
    /// Define errors
    
    private enum KeychainError: Error {
        case unhandledError(status: OSStatus)
        case itemNotFound
        case invalidItemData
    }
}
