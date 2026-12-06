import Foundation
import Testing
@testable import RepositoryDemoSupport

struct GitRepositoryTests {
    @Test func queriesPreserveIndexWorktreeAndBranch() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.remove() }
        try fixture.git(["init", "-b", "main"])
        try fixture.git(["config", "user.name", "Demo Test"])
        try fixture.git(["config", "user.email", "demo@example.test"])
        try fixture.write("file with spaces.txt", "original\n")
        try fixture.git(["add", "."])
        try fixture.git(["commit", "-m", "Initial commit", "-m", "Full message body."])
        try fixture.git(["branch", "feature/demo"])
        try fixture.write("file with spaces.txt", "staged\n")
        try fixture.git(["add", "."])
        try fixture.write("file with spaces.txt", "working\n")
        try fixture.write("untracked\nname.txt", "new\n")
        let before = try fixture.git(["status", "--porcelain=v1", "-z"])
        let indexBefore = try Data(contentsOf: fixture.url.appendingPathComponent(".git/index"))
        let repository = try GitRepository(directory: fixture.url.path)
        let snapshot = try repository.snapshot()
        #expect(snapshot.branch == "main")
        #expect(snapshot.branches == ["feature/demo", "main"])
        #expect(snapshot.commits.first?.subject == "Initial commit")
        let file = try #require(snapshot.files.first { $0.path == "file with spaces.txt" })
        #expect(file.status == "MM")
        #expect(try repository.diff(file, staged: false).contains("+working"))
        #expect(try repository.diff(file, staged: true).contains("+staged"))
        let patch = try repository.show(commit: #require(snapshot.commits.first?.hash))
        #expect(patch.contains("Initial commit"))
        #expect(patch.contains("Full message body."))
        #expect(patch.contains("Author:     Demo Test"))
        #expect(patch.contains("AuthorDate:"))
        #expect(patch.contains("file with spaces.txt"))
        #expect(patch.contains("+original"))
        #expect(try repository.show(branch: "feature/demo").contains("Initial commit"))
        #expect(snapshot.files.contains { $0.path == "untracked\nname.txt" && $0.status == "??" })
        #expect(try fixture.git(["status", "--porcelain=v1", "-z"]) == before)
        #expect(try Data(contentsOf: fixture.url.appendingPathComponent(".git/index")) == indexBefore)
        #expect(try fixture.git(["branch", "--show-current"]).trimmingCharacters(in: .newlines) == "main")
        #expect(try String(contentsOf: fixture.url.appendingPathComponent("file with spaces.txt"), encoding: .utf8) == "working\n")
    }

    @Test func emptyDetachedAndRenamedRepositories() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.remove() }
        try fixture.git(["init", "-b", "main"])
        let repository = try GitRepository(directory: fixture.url.path)
        let empty = try repository.snapshot()
        #expect(empty.branch == "main")
        #expect(empty.files.isEmpty && empty.commits.isEmpty)
        try fixture.git(["config", "user.name", "Demo Test"])
        try fixture.git(["config", "user.email", "demo@example.test"])
        try fixture.write("old.txt", "hello\n")
        try fixture.git(["add", "."])
        try fixture.git(["commit", "-m", "Initial"])
        try fixture.git(["mv", "old.txt", "new.txt"])
        let renamed = try repository.snapshot()
        #expect(renamed.files == [.init(path: "new.txt", status: "R ")])
        #expect(try repository.diff(renamed.files[0], staged: true).contains("new.txt"))
        try fixture.git(["checkout", "--detach"])
        #expect(try repository.snapshot().branch == "detached HEAD")
        let nested = fixture.url.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        #expect(try GitRepository(directory: nested.path).directory == fixture.url.path)
    }

    @Test @MainActor func commitViewerHandlesEmptyHistoryNavigationAndRefresh() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.remove() }
        try fixture.git(["init", "-b", "main"])
        try fixture.git(["config", "user.name", "Demo Test"])
        try fixture.git(["config", "user.email", "demo@example.test"])
        let repository = try GitRepository(directory: fixture.url.path)
        var model = try RepositoryViewModel(repository: repository)
        model.showCommit()
        #expect(model.inspection == .commit)
        #expect(model.output == "No commits yet in this repository.")

        try fixture.write("file.txt", "first\n")
        try fixture.git(["add", "."])
        try fixture.git(["commit", "-m", "First commit", "-m", "Full body"])
        model.refresh()
        let first = try #require(model.commit)
        #expect(model.inspection == .commit)
        #expect(model.output.contains("Full body"))
        #expect(model.output.contains("+first"))
        try fixture.write("file.txt", "second\n")
        try fixture.git(["add", "."])
        try fixture.git(["commit", "-m", "Second commit"])
        model.refresh()
        #expect(model.commit == first)
        model.moveCommit(by: -1)
        #expect(model.commit != first)
        guard case .pending(let newer) = model.commitLoad else {
            Issue.record("Expected a request for the newer commit")
            return
        }
        model.finishCommit(newer, result: Result { try repository.show(commit: newer.hash) })
        #expect(model.output.contains("Second commit"))
        #expect(model.output.contains("+second"))
        model.moveCommit(by: 1)
        #expect(model.commit == first)
        model.moveCommit(by: 1)
        #expect(model.commit == first)
        guard case .pending(let older) = model.commitLoad else {
            Issue.record("Expected a request for the older commit")
            return
        }
        model.showWorkingDiff()
        model.finishCommit(older, result: .success("Obsolete commit output"))
        #expect(model.inspection == .workingTree)
        #expect(!model.output.contains("Obsolete commit output"))
        model.showCommit()
        guard case .pending(let selected) = model.commitLoad else {
            Issue.record("Expected a request for the selected commit")
            return
        }
        #expect(selected.id != older.id)
        model.finishCommit(older, result: .success("Obsolete commit output"))
        #expect(model.output != "Obsolete commit output")
        model.finishCommit(selected, result: Result { try repository.show(commit: selected.hash) })
        #expect(model.output.contains("Full body"))
        let cleanModel = try RepositoryViewModel(repository: repository)
        #expect(cleanModel.inspection == .commit)
        #expect(cleanModel.output.contains("Second commit"))
    }

    @Test func invalidRepositoryReportsGitError() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.remove() }
        #expect(throws: GitRepository.Failure.self) { try GitRepository(directory: fixture.url.path) }
    }
}

struct RepositoryFixture {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
    func write(_ path: String, _ value: String) throws {
        try value.write(to: url.appendingPathComponent(path), atomically: true, encoding: .utf8)
    }
    @discardableResult func git(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "-C", url.path] + arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw GitRepository.Failure(message: String(decoding: data, as: UTF8.self))
        }
        return String(decoding: data, as: UTF8.self)
    }
}
