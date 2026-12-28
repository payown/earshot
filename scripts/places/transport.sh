#!/bin/bash
# Local-only coordination exercise. No provider or user directories.
set -euo pipefail
work=$(mktemp -d)
{
    cat <<'SWIFT'
import OSLog
enum AppLog { static let data = Logger(subsystem: "invalid.example.synthetic", category: "Validation") }
enum ListeningPlacesInboundParseError: Error { case tooLarge }
SWIFT
    cat Earshot/Features/ListeningPlaces/Data/ListeningPlacesFileTransport.swift
    cat <<'SWIFT'
let root = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let bookmark = try root.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
let actor = ListeningPlacesFileTransport()
let id = "1234abcd"
let first = Data("first synthetic".utf8)
let second = Data("second synthetic".utf8)
let other = Data("copied id".utf8)
try await actor.prepareFolder(bookmarkData: bookmark)
let file = root.appending(path: "Listening Places/devices/1234abcd.json")
try await actor.replaceDeviceFile(bookmarkData: bookmark, deviceID: id, expected: nil, with: first)
let initial = try Data(contentsOf: file)
precondition(initial == first)
do {
    try await actor.replaceDeviceFile(bookmarkData: bookmark, deviceID: id, expected: nil, with: other)
    fatalError("Unexpected replacement")
} catch ListeningPlacesFileError.deviceFileChanged {}
do {
    try await actor.replaceDeviceFile(bookmarkData: bookmark, deviceID: id, expected: first, with: Data(count: 2_097_153))
    fatalError("Oversize allowed")
} catch ListeningPlacesInboundParseError.tooLarge {}
try await actor.replaceDeviceFile(bookmarkData: bookmark, deviceID: id, expected: first, with: second)
try other.write(to: file, options: .atomic)
do {
    try await actor.removeDeviceFileIfUnchanged(bookmarkData: bookmark, deviceID: id, expected: second)
    fatalError("Foreign file removed")
} catch ListeningPlacesFileError.deviceFileChanged {}
do {
    try await actor.replaceDeviceFile(bookmarkData: bookmark, deviceID: id, expected: second, with: first)
    fatalError("External edit replaced")
} catch ListeningPlacesFileError.deviceFileChanged {}
let directory = file.deletingLastPathComponent()
try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
do {
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
    try await actor.replaceDeviceFile(bookmarkData: bookmark, deviceID: id, expected: other, with: first)
    fatalError("Read-only folder reported success")
} catch {
    let failure = error as NSError
    precondition(failure.domain == NSCocoaErrorDomain && failure.code == NSFileWriteNoPermissionError
                 || failure.domain == NSPOSIXErrorDomain && failure.code == Int(EACCES))
}
print("Guide 17 and 19 passed with local file coordination")
let final = try Data(contentsOf: file)
precondition(final == other)
let staged = file.deletingLastPathComponent().appending(path: ".unfinished.tmp")
try first.write(to: staged)
let result = try await actor.readOtherDeviceFiles(bookmarkData: bookmark, excludingDeviceID: "abcdef12")
precondition(result.files.count == 1 && result.files.first?.data == other)
print("macOS local coordination, exclusive creation, oversize rejection, replacement, interrupted staging and conflict protection passed")
SWIFT
} > "$work/check.swift"
ulimit -c 0
nice -n 19 xcrun swift -swift-version 6 "$work/check.swift" "$work"
