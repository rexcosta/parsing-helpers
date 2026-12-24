import XCTest
import MermaidCore
import MermaidGitgraph
import ParserCore

final class MermaidGitgraphTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = GitgraphParser()

    private func parse(_ source: String) -> (GitgraphDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Empty Diagram

    func test_emptyDiagram() {
        let (diagram, diag) = parse("gitGraph\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 0)
        XCTAssertEqual(diagram?.currentBranch, "main")
        XCTAssertEqual(diagram?.direction, .leftToRight)
    }

    // MARK: - Commit Statements

    func test_basicCommits() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            commit
            commit
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 3)

        // All should be on main branch
        for commit in diagram?.commits ?? [] {
            XCTAssertEqual(commit.branch, "main")
            XCTAssertEqual(commit.type, .normal)
        }
    }

    func test_commitWithId() {
        let (diagram, diag) = parse("""
        gitGraph
            commit id:"initial"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let commit = diagram?.commits.first
        XCTAssertEqual(commit?.id, "initial")
        XCTAssertTrue(commit?.customId ?? false)
    }

    func test_commitWithMessage() {
        let (diagram, diag) = parse("""
        gitGraph
            commit msg:"Initial commit"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let commit = diagram?.commits.first
        XCTAssertEqual(commit?.message, "Initial commit")
    }

    func test_commitWithBareStringMessage() {
        let (diagram, diag) = parse("""
        gitGraph
            commit "First commit"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let commit = diagram?.commits.first
        XCTAssertEqual(commit?.message, "First commit")
    }

    func test_commitWithTag() {
        let (diagram, diag) = parse("""
        gitGraph
            commit tag:"v1.0"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let commit = diagram?.commits.first
        XCTAssertEqual(commit?.tags, ["v1.0"])
    }

    func test_commitWithType() {
        let (diagram, diag) = parse("""
        gitGraph
            commit type:NORMAL
            commit type:REVERSE
            commit type:HIGHLIGHT
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 3)

        XCTAssertEqual(diagram?.commits[0].type, .normal)
        XCTAssertEqual(diagram?.commits[1].type, .reverse)
        XCTAssertEqual(diagram?.commits[2].type, .highlight)
    }

    func test_commitWithAllProperties() {
        let (diagram, diag) = parse("""
        gitGraph
            commit id:"initial" msg:"Initial commit" tag:"v0.1" type:HIGHLIGHT
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let commit = diagram?.commits.first
        XCTAssertEqual(commit?.id, "initial")
        XCTAssertEqual(commit?.message, "Initial commit")
        XCTAssertEqual(commit?.tags, ["v0.1"])
        XCTAssertEqual(commit?.type, .highlight)
        XCTAssertTrue(commit?.customId ?? false)
        XCTAssertEqual(commit?.customType, .highlight)
    }

    // MARK: - Branch Statements

    func test_branchCreation() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature
            commit
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 2)

        // First commit on main, second on feature
        XCTAssertEqual(diagram?.commits[0].branch, "main")
        XCTAssertEqual(diagram?.commits[1].branch, "feature")
        XCTAssertEqual(diagram?.currentBranch, "feature")

        // Check branch exists
        XCTAssertTrue(diagram?.branches.contains { $0.name == "feature" } ?? false)
    }

    func test_branchWithOrder() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature order:2
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let featureBranch = diagram?.branches.first { $0.name == "feature" }
        XCTAssertNotNil(featureBranch)
        XCTAssertEqual(featureBranch?.order, 2)
    }

    // MARK: - Checkout / Switch

    func test_checkout() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature
            commit
            checkout main
            commit
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 3)

        XCTAssertEqual(diagram?.commits[0].branch, "main")
        XCTAssertEqual(diagram?.commits[1].branch, "feature")
        XCTAssertEqual(diagram?.commits[2].branch, "main")
    }

    func test_switch() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature
            commit
            switch main
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.currentBranch, "main")
    }

    // MARK: - Merge

    func test_simpleMerge() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature
            commit
            checkout main
            merge feature
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 3)

        let mergeCommit = diagram?.commits.last
        XCTAssertEqual(mergeCommit?.type, .merge)
        XCTAssertEqual(mergeCommit?.branch, "main")
        XCTAssertEqual(mergeCommit?.parents.count, 2)
    }

    func test_mergeWithProperties() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature
            commit
            checkout main
            merge feature id:"merge-1" tag:"v2.0" type:REVERSE
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let mergeCommit = diagram?.commits.last
        XCTAssertEqual(mergeCommit?.id, "merge-1")
        XCTAssertEqual(mergeCommit?.tags, ["v2.0"])
        XCTAssertEqual(mergeCommit?.type, .merge)
        XCTAssertEqual(mergeCommit?.customType, .reverse)
        XCTAssertTrue(mergeCommit?.customId ?? false)
    }

    // MARK: - Cherry-Pick

    func test_cherryPick() {
        let (diagram, diag) = parse("""
        gitGraph
            commit id:"base"
            branch feature
            commit id:"feat-1"
            checkout main
            cherry-pick id:"feat-1"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let cpCommit = diagram?.commits.last
        XCTAssertEqual(cpCommit?.type, .cherryPick)
        XCTAssertEqual(cpCommit?.branch, "main")
        XCTAssertEqual(cpCommit?.tags, ["cherry-pick:feat-1"])
    }

    func test_cherryPickWithParent() {
        let (diagram, diag) = parse("""
        gitGraph
            commit id:"c1"
            branch feature
            commit id:"c2"
            checkout main
            merge feature id:"m1"
            branch hotfix
            commit id:"c3"
            checkout main
            cherry-pick id:"m1" parent:"c1"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let cpCommit = diagram?.commits.last
        XCTAssertEqual(cpCommit?.type, .cherryPick)
        XCTAssertEqual(cpCommit?.tags, ["cherry-pick:m1|parent:c1"])
    }

    // MARK: - Branch Tracking

    func test_multipleBranches() {
        let (diagram, diag) = parse("""
        gitGraph
            commit id:"c1"
            commit id:"c2"
            branch develop
            commit id:"d1"
            branch feature
            commit id:"f1"
            commit id:"f2"
            checkout develop
            commit id:"d2"
            checkout main
            commit id:"c3"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.commits.count, 7)

        // Verify branch assignments
        XCTAssertEqual(diagram?.commits[0].branch, "main") // c1
        XCTAssertEqual(diagram?.commits[1].branch, "main") // c2
        XCTAssertEqual(diagram?.commits[2].branch, "develop") // d1
        XCTAssertEqual(diagram?.commits[3].branch, "feature") // f1
        XCTAssertEqual(diagram?.commits[4].branch, "feature") // f2
        XCTAssertEqual(diagram?.commits[5].branch, "develop") // d2
        XCTAssertEqual(diagram?.commits[6].branch, "main") // c3
    }

    // MARK: - Error: Duplicate Branch

    func test_duplicateBranch() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            branch feature
            commit
            branch feature
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)

        let errors = diag.errors
        XCTAssertTrue(errors.contains { $0.message.contains("already exists") })
    }

    // MARK: - Error: Checkout Non-Existent Branch

    func test_checkoutNonExistentBranch() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            checkout nonexistent
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)

        let errors = diag.errors
        XCTAssertTrue(errors.contains { $0.message.contains("does not exist") })
    }

    // MARK: - Error: Merge Into Self

    func test_mergeIntoSelf() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            merge main
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)

        let errors = diag.errors
        XCTAssertTrue(errors.contains { $0.message.contains("Cannot merge") })
    }

    // MARK: - Error: Cherry-Pick Without ID

    func test_cherryPickWithoutId() {
        let (diagram, diag) = parse("""
        gitGraph
            commit
            cherry-pick tag:"v1"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)

        let errors = diag.errors
        XCTAssertTrue(errors.contains { $0.message.contains("cherry-pick requires an id:") })
    }

    // MARK: - Error Recovery

    func test_errorRecoverySkipsUnrecognizedLines() {
        let (diagram, _) = parse("""
        gitGraph
            commit
            invalidCommand something
            commit
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.commits.count, 2)
    }

    // MARK: - Missing gitGraph Keyword

    func test_missingKeyword() {
        let (diagram, diag) = parse("erDiagram\n  A ||--o{ B : x")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - Complex Workflow

    func test_complexMultiBranchWorkflow() {
        let (diagram, diag) = parse("""
        gitGraph
            commit id:"c1"
            commit id:"c2"
            branch develop
            commit id:"d1"
            branch feature
            commit id:"f1"
            commit id:"f2"
            checkout develop
            merge feature
            checkout main
            merge develop
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // 5 normal commits + 2 merge commits = 7 commits
        XCTAssertEqual(diagram?.commits.count, 7)

        let normalCommits = diagram?.commits.filter { $0.type == .normal } ?? []
        let mergeCommits = diagram?.commits.filter { $0.type == .merge } ?? []
        XCTAssertEqual(normalCommits.count, 5)
        XCTAssertEqual(mergeCommits.count, 2)
    }
}
