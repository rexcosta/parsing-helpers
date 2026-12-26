import Foundation
import Testing
import MermaidCore
import MermaidGitgraph
import ParserCore

// MARK: - AC-Traced Gitgraph Tests
// Covers: GIT-01 through GIT-67, TC-GIT-01 through TC-GIT-20
// from mermaid-gitgraph-acceptance-criteria.md

@Suite("Gitgraph AC Tests")
struct MermaidGitgraphACTests {

  let lexer = MermaidLexer()
  let parser = GitgraphParser()

  private func parse(_ source: String) -> (GitgraphDiagram?, DiagnosticCollection) {
    let tokens = lexer.tokenize(source)
    return parser.parse(tokens: tokens, source: source)
  }

  @Test("Tokens that lack the `.eof` at the end do not hang the parser")
  func tokensWithoutEndMarker() {
    let tokens = lexer.tokenize("%%{").dropLast()
    #expect(parser.parse(tokens: Array(tokens), source: "%%{").0 == nil)
  }

  // MARK: - 11.1 AST Types (GIT-01, GIT-02, GIT-03)

  @Test("GIT-01: Parser produces GitgraphDiagram root node with commits, branches, metadata")
  func git01_rootNode() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature\n  commit")
    #expect(diagram != nil)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.count == 2)
    #expect(diagram?.branches.count == 2) // main + feature
    #expect(diagram?.currentBranch == "feature")
  }

  @Test("GIT-02: All gitgraph AST types conform to Sendable, Equatable, Codable")
  func git02_conformance() {
    let range = SourceRange.empty
    let commit1 = GitgraphCommit(
      id: "a", message: "", seq: 0, type: .normal, tags: [],
      parents: [], branch: "main", customId: false, customType: nil, range: range
    )
    let commit2 = GitgraphCommit(
      id: "a", message: "", seq: 0, type: .normal, tags: [],
      parents: [], branch: "main", customId: false, customType: nil, range: range
    )
    #expect(commit1 == commit2)

    let branch1 = GitgraphBranch(name: "main", order: 0, range: range)
    let branch2 = GitgraphBranch(name: "main", order: 0, range: range)
    #expect(branch1 == branch2)

    let d1 = GitgraphDiagram(commits: [], branches: [], currentBranch: "main", range: range)
    let d2 = GitgraphDiagram(commits: [], branches: [], currentBranch: "main", range: range)
    #expect(d1 == d2)

    // Codable round-trip
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let data = try! encoder.encode(d1)
    let decoded = try! decoder.decode(GitgraphDiagram.self, from: data)
    #expect(decoded == d1)
  }

  @Test("GIT-03: Every AST node carries a range")
  func git03_sourceRange() {
    let (diagram, _) = parse("gitGraph\n  commit\n  branch feature\n  commit")
    #expect(diagram != nil)
    #expect(diagram!.range != .empty)
    for commit in diagram!.commits {
      #expect(commit.range != .empty)
    }
    for branch in diagram!.branches where branch.name != "main" {
      #expect(branch.range != .empty)
    }
  }

  // MARK: - 11.2 Declaration and Direction Parsing (GIT-04 through GIT-09)

  @Test("GIT-04: gitGraph with no direction defaults to .leftToRight")
  func git04_defaultDirection() {
    let (diagram, diag) = parse("gitGraph\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .leftToRight)
  }

  @Test("GIT-05: gitGraph LR: declares .leftToRight")
  func git05_directionLR() {
    let (diagram, diag) = parse("gitGraph LR:\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .leftToRight)
  }

  @Test("GIT-06: gitGraph TB: declares .topToBottom")
  func git06_directionTB() {
    let (diagram, diag) = parse("gitGraph TB:\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .topToBottom)
  }

  @Test("GIT-07: gitGraph BT: declares .bottomToTop")
  func git07_directionBT() {
    let (diagram, diag) = parse("gitGraph BT:\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .bottomToTop)
  }

  @Test("GIT-08: gitGraph: (colon, no direction) defaults to .leftToRight")
  func git08_colonNoDirection() {
    let (diagram, diag) = parse("gitGraph:\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .leftToRight)
  }

  @Test("GIT-09: RL direction produces syntaxError and falls back to .leftToRight")
  func git09_rlDirection() {
    let (diagram, diag) = parse("gitGraph RL:\n  commit")
    #expect(diagram != nil)
    #expect(diagram?.direction == .leftToRight)
    let errors = diag.errors
    #expect(errors.contains { $0.message.contains("does not support RL") })
  }

  // MARK: - 11.3 Main Branch Initialization (GIT-10 through GIT-12)

  @Test("GIT-10: Parser creates default main branch named 'main'")
  func git10_mainBranch() {
    let (diagram, _) = parse("gitGraph\n")
    #expect(diagram?.mainBranchName == "main")
    #expect(diagram?.branches.contains { $0.name == "main" } == true)
  }

  @Test("GIT-11: Main branch display order defaults to 0")
  func git11_mainBranchOrder() {
    let (diagram, _) = parse("gitGraph\n")
    #expect(diagram?.mainBranchOrder == 0)
    let mainBranch = diagram?.branches.first { $0.name == "main" }
    #expect(mainBranch?.order == 0)
  }

  @Test("GIT-12: currentBranch is main on init; no auto-commit")
  func git12_currentBranch() {
    let (diagram, _) = parse("gitGraph\n")
    #expect(diagram?.currentBranch == "main")
    #expect(diagram?.commits.isEmpty == true)
  }

  // MARK: - 11.4 Commit Parsing (GIT-13 through GIT-25)

  @Test("GIT-13: Bare commit creates auto-id, empty message, .normal, no tags")
  func git13_bareCommit() {
    let (diagram, diag) = parse("gitGraph\n  commit")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit != nil)
    #expect(commit?.message == "")
    #expect(commit?.type == .normal)
    #expect(commit?.tags.isEmpty == true)
    #expect(commit?.customId == false)
  }

  @Test("GIT-14: commit id:'custom-id' sets customId true")
  func git14_customId() {
    let (diagram, diag) = parse("gitGraph\n  commit id:\"custom-id\"")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.id == "custom-id")
    #expect(commit?.customId == true)
  }

  @Test("GIT-15: commit msg:'message text' sets message")
  func git15_msgProperty() {
    let (diagram, diag) = parse("gitGraph\n  commit msg:\"message text\"")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.first?.message == "message text")
  }

  @Test("GIT-16: commit 'message text' (bare string) sets message")
  func git16_bareStringMessage() {
    let (diagram, diag) = parse("gitGraph\n  commit \"message text\"")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.first?.message == "message text")
  }

  @Test("GIT-17: commit tag:'v1.0' creates single-tag commit")
  func git17_singleTag() {
    let (diagram, diag) = parse("gitGraph\n  commit tag:\"v1.0\"")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.first?.tags == ["v1.0"])
  }

  @Test("GIT-18: Multiple tag: properties are additive")
  func git18_multipleTags() {
    let (diagram, diag) = parse("gitGraph\n  commit tag:\"v1.0\" tag:\"release\"")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.first?.tags == ["v1.0", "release"])
  }

  @Test("GIT-19: commit type:NORMAL sets type and customType")
  func git19_typeNormal() {
    let (diagram, diag) = parse("gitGraph\n  commit type:NORMAL")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.type == .normal)
    #expect(commit?.customType == .normal)
  }

  @Test("GIT-20: commit type:REVERSE sets type and customType")
  func git20_typeReverse() {
    let (diagram, diag) = parse("gitGraph\n  commit type:REVERSE")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.type == .reverse)
    #expect(commit?.customType == .reverse)
  }

  @Test("GIT-21: commit type:HIGHLIGHT sets type and customType")
  func git21_typeHighlight() {
    let (diagram, diag) = parse("gitGraph\n  commit type:HIGHLIGHT")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.type == .highlight)
    #expect(commit?.customType == .highlight)
  }

  @Test("GIT-22: Commit properties in any order")
  func git22_propertiesAnyOrder() {
    let (diagram, diag) = parse("gitGraph\n  commit tag:\"v1\" id:\"abc\" msg:\"init\" type:NORMAL")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.id == "abc")
    #expect(commit?.message == "init")
    #expect(commit?.tags == ["v1"])
    #expect(commit?.type == .normal)
  }

  @Test("GIT-24: Commit seq field is 0-based sequential")
  func git24_sequentialSeq() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  commit\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits[0].seq == 0)
    #expect(diagram?.commits[1].seq == 1)
    #expect(diagram?.commits[2].seq == 2)
  }

  @Test("GIT-25: Auto-generated commit IDs are implementation-defined")
  func git25_autoGeneratedId() {
    let (diagram, diag) = parse("gitGraph\n  commit")
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.id.isEmpty == false)
    #expect(commit?.customId == false)
  }

  // MARK: - Commit Parent Tracking (GIT-26 through GIT-29)

  @Test("GIT-26: First commit on branch with no HEAD has empty parents")
  func git26_rootCommitParents() {
    let (diagram, diag) = parse("gitGraph\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.first?.parents == [])
  }

  @Test("GIT-27: Subsequent commit has single parent (current HEAD)")
  func git27_singleParent() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  commit")
    #expect(!diag.hasErrors)
    let commits = diagram!.commits
    #expect(commits[1].parents == [commits[0].id])
  }

  @Test("GIT-28: Commit's branch field records the branch name")
  func git28_branchField() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.commits[0].branch == "main")
    #expect(diagram?.commits[1].branch == "feature")
  }

  @Test("GIT-29: After commit, branch HEAD updates to new commit ID")
  func git29_headUpdate() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  commit")
    #expect(!diag.hasErrors)
    let commits = diagram!.commits
    // Third commit would have second commit as parent
    let (diagram2, _) = parse("gitGraph\n  commit\n  commit\n  commit")
    let c2 = diagram2!.commits
    #expect(c2[2].parents == [c2[1].id])
    _ = commits // suppress warning
  }

  // MARK: - 11.5 Branch Parsing (GIT-30 through GIT-37)

  @Test("GIT-30: branch creates new branch with HEAD from current branch")
  func git30_branchCreation() {
    let (diagram, diag) = parse("gitGraph\n  commit id:\"c1\"\n  branch feature\n  commit")
    #expect(!diag.hasErrors)
    // Second commit on feature should have c1 as parent (inherited HEAD)
    #expect(diagram?.commits[1].parents == ["c1"])
    #expect(diagram?.commits[1].branch == "feature")
  }

  @Test("GIT-31: Quoted branch name with special characters")
  func git31_quotedBranchName() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch \"feature/my-branch\"\n  commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.branches.contains { $0.name == "feature/my-branch" } == true)
    #expect(diagram?.commits[1].branch == "feature/my-branch")
  }

  @Test("GIT-32: branch with order:N sets display order")
  func git32_branchOrder() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature order:3")
    #expect(!diag.hasErrors)
    let featureBranch = diagram?.branches.first { $0.name == "feature" }
    #expect(featureBranch?.order == 3)
  }

  @Test("GIT-33: Auto-checkout after branch creation")
  func git33_autoCheckout() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature")
    #expect(!diag.hasErrors)
    #expect(diagram?.currentBranch == "feature")
  }

  @Test("GIT-35: Duplicate branch produces semanticError")
  func git35_duplicateBranch() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature\n  commit\n  branch feature")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Branch 'feature' already exists") })
  }

  @Test("GIT-36: Branch creation when no commits exist is valid")
  func git36_branchNoCommits() {
    let (diagram, diag) = parse("gitGraph\n  branch feature")
    #expect(!diag.hasErrors)
    #expect(diagram?.branches.contains { $0.name == "feature" } == true)
    #expect(diagram?.currentBranch == "feature")
  }

  // MARK: - 11.6 Checkout / Switch (GIT-38 through GIT-40)

  @Test("GIT-38: checkout switches currentBranch")
  func git38_checkout() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature\n  commit\n  checkout main")
    #expect(!diag.hasErrors)
    #expect(diagram?.currentBranch == "main")
  }

  @Test("GIT-39: switch is alias for checkout")
  func git39_switchAlias() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature\n  commit\n  switch main")
    #expect(!diag.hasErrors)
    #expect(diagram?.currentBranch == "main")
  }

  @Test("GIT-40: Checkout non-existent branch produces semanticError")
  func git40_checkoutNonExistent() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  checkout nonexistent")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Branch 'nonexistent' does not exist") })
    #expect(diagram?.currentBranch == "main") // unchanged
  }

  // MARK: - 11.7 Merge Parsing (GIT-41 through GIT-50)

  @Test("GIT-41: merge creates merge commit with two parents and type .merge")
  func git41_simpleMerge() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"c1"
      branch feature
      commit id:"f1"
      checkout main
      merge feature
    """)
    #expect(!diag.hasErrors)
    let mergeCommit = diagram?.commits.last
    #expect(mergeCommit?.type == .merge)
    #expect(mergeCommit?.parents.count == 2)
    #expect(mergeCommit?.parents.contains("c1") == true)
    #expect(mergeCommit?.parents.contains("f1") == true)
    #expect(mergeCommit?.branch == "main")
  }

  @Test("GIT-42: merge with custom id")
  func git42_mergeCustomId() {
    let (diagram, diag) = parse("""
    gitGraph
      commit
      branch feature
      commit
      checkout main
      merge feature id:"merge-1"
    """)
    #expect(!diag.hasErrors)
    let mergeCommit = diagram?.commits.last
    #expect(mergeCommit?.id == "merge-1")
    #expect(mergeCommit?.customId == true)
  }

  @Test("GIT-43: merge with tag")
  func git43_mergeTag() {
    let (diagram, diag) = parse("""
    gitGraph
      commit
      branch feature
      commit
      checkout main
      merge feature tag:"v2.0"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.last?.tags == ["v2.0"])
  }

  @Test("GIT-44: merge with type:REVERSE sets customType but base type remains .merge")
  func git44_mergeCustomType() {
    let (diagram, diag) = parse("""
    gitGraph
      commit
      branch feature
      commit
      checkout main
      merge feature type:REVERSE
    """)
    #expect(!diag.hasErrors)
    let mergeCommit = diagram?.commits.last
    #expect(mergeCommit?.type == .merge)
    #expect(mergeCommit?.customType == .reverse)
  }

  @Test("GIT-46: Merge into self produces semanticError")
  func git46_mergeIntoSelf() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  merge main")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Cannot merge branch 'main' into itself") })
  }

  @Test("GIT-47: Merge when target has no commits produces semanticError")
  func git47_mergeNoCommits() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  branch feature\n  checkout main\n  merge feature")
    #expect(diagram != nil)
    // feature has no commits (only inherited HEAD from main)
    // The merge should still be valid since feature inherits main's HEAD
    // Actually, when branch feature is created, it inherits main's HEAD.
    // So both branches have the same HEAD, triggering GIT-49.
    #expect(diag.hasErrors)
  }

  @Test("GIT-48: Merging non-existent branch produces semanticError")
  func git48_mergeNonExistent() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  merge nonexistent")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Branch 'nonexistent' does not exist") })
  }

  @Test("GIT-50: Multiple tag: on merge are additive")
  func git50_mergeMultipleTags() {
    let (diagram, diag) = parse("""
    gitGraph
      commit
      branch feature
      commit
      checkout main
      merge feature tag:"v2.0" tag:"release"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.last?.tags == ["v2.0", "release"])
  }

  // MARK: - 11.8 Cherry-Pick Parsing (GIT-51 through GIT-63)

  @Test("GIT-51: cherry-pick id:'abc' creates cherry-pick commit")
  func git51_cherryPick() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"base"
      branch feature
      commit id:"feat-1"
      checkout main
      cherry-pick id:"feat-1"
    """)
    #expect(!diag.hasErrors)
    let cpCommit = diagram?.commits.last
    #expect(cpCommit?.type == .cherryPick)
    #expect(cpCommit?.branch == "main")
  }

  @Test("GIT-52: Cherry-pick has parents [currentHead, sourceId] and type .cherryPick")
  func git52_cherryPickParents() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"base"
      branch feature
      commit id:"feat-1"
      checkout main
      cherry-pick id:"feat-1"
    """)
    #expect(!diag.hasErrors)
    let cpCommit = diagram?.commits.last
    #expect(cpCommit?.type == .cherryPick)
    #expect(cpCommit?.parents.count == 2)
    #expect(cpCommit?.parents.contains("base") == true)
    #expect(cpCommit?.parents.contains("feat-1") == true)
  }

  @Test("GIT-53: cherry-pick with custom tag")
  func git53_cherryPickCustomTag() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"base"
      branch feature
      commit id:"feat-1"
      checkout main
      cherry-pick id:"feat-1" tag:"picked"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.last?.tags == ["picked"])
  }

  @Test("GIT-54: Default cherry-pick tag is 'cherry-pick:{sourceId}'")
  func git54_defaultCherryPickTag() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"base"
      branch feature
      commit id:"feat-1"
      checkout main
      cherry-pick id:"feat-1"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.last?.tags == ["cherry-pick:feat-1"])
  }

  @Test("GIT-55: cherry-pick with parent: for merge commit")
  func git55_cherryPickParent() {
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
    #expect(!diag.hasErrors)
    let cpCommit = diagram?.commits.last
    #expect(cpCommit?.type == .cherryPick)
    #expect(cpCommit?.tags == ["cherry-pick:m1|parent:c1"])
  }

  @Test("GIT-56: cherry-pick without id: produces syntaxError")
  func git56_cherryPickNoId() {
    let (diagram, diag) = parse("gitGraph\n  commit\n  cherry-pick tag:\"v1\"")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("cherry-pick requires an id: property") })
  }

  @Test("GIT-57: Cherry-pick properties in any order")
  func git57_cherryPickAnyOrder() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"base"
      branch feature
      commit id:"feat-1"
      checkout main
      cherry-pick tag:"v1" id:"feat-1"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.last?.tags == ["v1"])
  }

  @Test("GIT-58: Cherry-pick nonexistent commit produces semanticError")
  func git58_cherryPickNotFound() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"base"
      cherry-pick id:"nonexistent"
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Commit 'nonexistent' not found") })
  }

  @Test("GIT-59: Cherry-pick from current branch produces semanticError")
  func git59_cherryPickSameBranch() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"c1"
      commit id:"c2"
      cherry-pick id:"c1"
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("already on the current branch") })
  }

  @Test("GIT-60: Cherry-pick merge without parent: produces semanticError")
  func git60_cherryPickMergeNoParent() {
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
      cherry-pick id:"m1"
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("requires a parent: property") })
  }

  @Test("GIT-62: Duplicate commit IDs produce semanticError")
  func git62_duplicateCommitId() {
    let (diagram, diag) = parse("gitGraph\n  commit id:\"dup\"\n  commit id:\"dup\"")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Duplicate commit ID 'dup'") })
  }

  @Test("GIT-63: parent: on non-merge commit emits warning")
  func git63_parentOnNonMerge() {
    let (diagram, diag) = parse("""
    gitGraph
      commit id:"c1"
      branch feature
      commit id:"c2"
      checkout main
      cherry-pick id:"c2" parent:"c1"
    """)
    #expect(diagram != nil)
    let warnings = diag.all.filter { $0.severity == .warning }
    #expect(warnings.contains { $0.message.contains("parent: property is only meaningful for merge commits") })
  }

  // MARK: - 11.9 Error Handling (GIT-65 through GIT-67)

  @Test("GIT-65: Unknown commit type produces syntaxError, falls back to .normal")
  func git65_unknownCommitType() {
    let (diagram, diag) = parse("gitGraph\n  commit type:INVALID")
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Unknown commit type") })
    #expect(diagram?.commits.first?.type == .normal) // fallback
  }

  // MARK: - TC-GIT-01: Minimal Gitgraph

  @Test("TC-GIT-01: Three commits on main with parent chain")
  func tcGit01_minimal() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        commit
        commit
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .leftToRight)
    #expect(diagram?.commits.count == 3)
    #expect(diagram?.currentBranch == "main")

    let commits = diagram!.commits
    // Parent chain
    #expect(commits[0].parents == [])
    #expect(commits[1].parents == [commits[0].id])
    #expect(commits[2].parents == [commits[1].id])

    // All on main
    for c in commits {
      #expect(c.branch == "main")
    }
  }

  // MARK: - TC-GIT-02: Direction Variant (TB)

  @Test("TC-GIT-02: gitGraph TB: sets direction .topToBottom")
  func tcGit02_directionTB() {
    let (diagram, diag) = parse("gitGraph TB:\n    commit")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .topToBottom)
    #expect(diagram?.commits.count == 1)
  }

  // MARK: - TC-GIT-03: Commit with All Properties

  @Test("TC-GIT-03: Commit with id, msg, tag, type")
  func tcGit03_allProperties() {
    let (diagram, diag) = parse("""
    gitGraph
        commit id:"initial" msg:"Initial commit" tag:"v0.1" type:HIGHLIGHT
    """)
    #expect(!diag.hasErrors)
    let commit = diagram?.commits.first
    #expect(commit?.id == "initial")
    #expect(commit?.message == "Initial commit")
    #expect(commit?.tags == ["v0.1"])
    #expect(commit?.type == .highlight)
    #expect(commit?.customId == true)
    #expect(commit?.customType == .highlight)
  }

  // MARK: - TC-GIT-04: Bare String Message

  @Test("TC-GIT-04: Bare string and msg: both work")
  func tcGit04_bareStringMessage() {
    let (diagram, diag) = parse("""
    gitGraph
        commit "First commit"
        commit msg:"Second commit"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits[0].message == "First commit")
    #expect(diagram?.commits[1].message == "Second commit")
  }

  // MARK: - TC-GIT-05: Multiple Tags

  @Test("TC-GIT-05: Three tags on single commit")
  func tcGit05_multipleTags() {
    let (diagram, diag) = parse("""
    gitGraph
        commit tag:"v1.0" tag:"release" tag:"stable"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.first?.tags == ["v1.0", "release", "stable"])
  }

  // MARK: - TC-GIT-06: Branch and Auto-Checkout

  @Test("TC-GIT-06: Branch auto-checkout behavior")
  func tcGit06_branchAutoCheckout() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        branch feature
        commit
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.count == 2)
    #expect(diagram?.commits[0].branch == "main")
    #expect(diagram?.commits[1].branch == "feature")
  }

  // MARK: - TC-GIT-07: Branch with Order

  @Test("TC-GIT-07: Three branches with explicit orders")
  func tcGit07_branchOrder() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        branch feature order:2
        commit
        branch hotfix order:1
        commit
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.count == 3)

    let main = diagram?.branches.first { $0.name == "main" }
    let feature = diagram?.branches.first { $0.name == "feature" }
    let hotfix = diagram?.branches.first { $0.name == "hotfix" }

    #expect(main?.order == 0)
    #expect(feature?.order == 2)
    #expect(hotfix?.order == 1)

    #expect(diagram?.commits[0].branch == "main")
    #expect(diagram?.commits[1].branch == "feature")
    #expect(diagram?.commits[2].branch == "hotfix")
  }

  // MARK: - TC-GIT-08: Checkout and Switch

  @Test("TC-GIT-08: checkout and switch alternate branches correctly")
  func tcGit08_checkoutSwitch() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        branch feature
        commit
        checkout main
        commit
        switch feature
        commit
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.count == 4)
    #expect(diagram?.commits[0].branch == "main")
    #expect(diagram?.commits[1].branch == "feature")
    #expect(diagram?.commits[2].branch == "main")
    #expect(diagram?.commits[3].branch == "feature")
  }

  // MARK: - TC-GIT-09: Simple Merge

  @Test("TC-GIT-09: Simple merge creates merge commit")
  func tcGit09_simpleMerge() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        branch feature
        commit
        checkout main
        merge feature
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.count == 3) // 2 normal + 1 merge

    let mergeCommit = diagram?.commits.last
    #expect(mergeCommit?.type == .merge)
    #expect(mergeCommit?.branch == "main")
    #expect(mergeCommit?.parents.count == 2)
  }

  // MARK: - TC-GIT-10: Merge with Properties

  @Test("TC-GIT-10: Merge with id, tag, type properties")
  func tcGit10_mergeProperties() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        branch feature
        commit
        checkout main
        merge feature id:"merge-1" tag:"v2.0" type:REVERSE
    """)
    #expect(!diag.hasErrors)
    let mergeCommit = diagram?.commits.last
    #expect(mergeCommit?.id == "merge-1")
    #expect(mergeCommit?.tags == ["v2.0"])
    #expect(mergeCommit?.type == .merge)
    #expect(mergeCommit?.customType == .reverse)
    #expect(mergeCommit?.customId == true)
  }

  // MARK: - TC-GIT-11: Cherry-Pick

  @Test("TC-GIT-11: Cherry-pick with default tag")
  func tcGit11_cherryPick() {
    let (diagram, diag) = parse("""
    gitGraph
        commit id:"base"
        branch feature
        commit id:"feat-1"
        checkout main
        cherry-pick id:"feat-1"
    """)
    #expect(!diag.hasErrors)
    // 2 normal + 1 cherry-pick = 3 commits
    #expect(diagram?.commits.count == 3)

    let cpCommit = diagram?.commits.last
    #expect(cpCommit?.type == .cherryPick)
    #expect(cpCommit?.branch == "main")
    #expect(cpCommit?.parents.contains("base") == true)
    #expect(cpCommit?.parents.contains("feat-1") == true)
    #expect(cpCommit?.tags == ["cherry-pick:feat-1"])
  }

  // MARK: - TC-GIT-12: Cherry-Pick with Custom Tag

  @Test("TC-GIT-12: Cherry-pick with custom tag overrides default")
  func tcGit12_cherryPickCustomTag() {
    let (diagram, diag) = parse("""
    gitGraph
        commit id:"base"
        branch feature
        commit id:"feat-1"
        checkout main
        cherry-pick id:"feat-1" tag:"picked"
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.commits.last?.tags == ["picked"])
  }

  // MARK: - TC-GIT-13: Cherry-Pick of Merge Commit

  @Test("TC-GIT-13: Cherry-pick of merge commit with parent")
  func tcGit13_cherryPickMerge() {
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
    #expect(!diag.hasErrors)
    let cpCommit = diagram?.commits.last
    #expect(cpCommit?.type == .cherryPick)
    #expect(cpCommit?.tags == ["cherry-pick:m1|parent:c1"])
  }

  // MARK: - TC-GIT-14: Complex Multi-Branch Workflow

  @Test("TC-GIT-14: Complex workflow with merges across branches")
  func tcGit14_complexWorkflow() {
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
        merge feature id:"dm1"
        checkout main
        merge develop id:"mm1" tag:"v1.0"
    """)
    #expect(!diag.hasErrors)
    // 5 normal + 2 merge = 7 commits
    #expect(diagram?.commits.count == 7)

    let dm1 = diagram?.commits.first { $0.id == "dm1" }
    #expect(dm1?.type == .merge)
    #expect(dm1?.parents.contains("d1") == true)
    #expect(dm1?.parents.contains("f2") == true)

    let mm1 = diagram?.commits.first { $0.id == "mm1" }
    #expect(mm1?.type == .merge)
    #expect(mm1?.parents.contains("c2") == true)
    #expect(mm1?.parents.contains("dm1") == true)
    #expect(mm1?.tags == ["v1.0"])
  }

  // MARK: - TC-GIT-15: Duplicate Branch Error

  @Test("TC-GIT-15: Duplicate branch produces error, second is skipped")
  func tcGit15_duplicateBranch() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        branch feature
        commit
        branch feature
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Branch 'feature' already exists") })
    #expect(diagram?.commits.count == 2)
  }

  // MARK: - TC-GIT-16: Checkout Non-Existent Branch Error

  @Test("TC-GIT-16: Checkout non-existent branch keeps currentBranch unchanged")
  func tcGit16_checkoutNonExistent() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        checkout nonexistent
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Branch 'nonexistent' does not exist") })
    #expect(diagram?.currentBranch == "main")
    #expect(diagram?.commits.count == 1)
  }

  // MARK: - TC-GIT-17: Merge Into Self Error

  @Test("TC-GIT-17: Merge branch into itself produces error")
  func tcGit17_mergeIntoSelf() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        merge main
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("Cannot merge branch 'main' into itself") })
    #expect(diagram?.commits.count == 1) // no merge commit
  }

  // MARK: - TC-GIT-18: Cherry-Pick Without ID Error

  @Test("TC-GIT-18: cherry-pick without id: produces error")
  func tcGit18_cherryPickNoId() {
    let (diagram, diag) = parse("""
    gitGraph
        commit
        cherry-pick tag:"v1"
    """)
    #expect(diagram != nil)
    #expect(diag.hasErrors)
    #expect(diag.errors.contains { $0.message.contains("cherry-pick requires an id: property") })
    #expect(diagram?.commits.count == 1) // no cherry-pick commit
  }

  // MARK: - TC-GIT-19: Empty Gitgraph

  @Test("TC-GIT-19: Empty gitgraph produces valid diagram")
  func tcGit19_empty() {
    let (diagram, diag) = parse("gitGraph\n")
    #expect(!diag.hasErrors)
    #expect(diagram?.direction == .leftToRight)
    #expect(diagram?.commits.count == 0)
    #expect(diagram?.branches.contains { $0.name == "main" } == true)
    #expect(diagram?.currentBranch == "main")
  }

  // MARK: - TC-GIT-20: Accessibility Statements

  @Test("TC-GIT-20: Accessibility title and description parsed")
  func tcGit20_accessibility() {
    let (diagram, diag) = parse("""
    gitGraph
        accTitle: Git History
        accDescr: Shows the branching and merging history
        commit
        branch feature
        commit
        checkout main
        merge feature
    """)
    #expect(!diag.hasErrors)
    #expect(diagram?.accessibilityTitle == "Git History")
    #expect(diagram?.accessibilityDescription == "Shows the branching and merging history")
    #expect(diagram?.commits.count == 3) // 2 normal + 1 merge
  }

  @Test("GP-42 to GP-44: the lines of a description in braces are no statements, and the colon may be missing", arguments: [
    ("accDescr {\n  first line\n\n  branch x\n}", nil, "first line\nbranch x"), ("accDescr { one }", nil, "one"),
    ("accTitle: T\naccDescr : D: d", "T", "D: d"), ("accTitle T\naccDescr D", "T", "D"), ("accTitle\naccDescr", "", ""),
  ] as [(String, String?, String)])
  func gp44_accessibilityStatements(statement: String, title: String?, description: String) {
    for source in ["gitGraph\n\(statement)\ncommit id: \"a\"", "gitGraph\ncommit id: \"a\"\n\(statement)"] {
      let (diagram, diag) = parse(source)
      #expect(diag.isEmpty)
      #expect(diagram?.accessibilityTitle == title)
      #expect(diagram?.accessibilityDescription == description)
      #expect(diagram?.commits.map(\.id) == ["a"])
      #expect(diagram?.branches.map(\.name) == ["main"])
    }
  }

  // MARK: - GitgraphDirection enum values

  @Test("GitgraphDirection has correct raw values")
  func gitgraphDirection_rawValues() {
    #expect(GitgraphDirection.leftToRight.rawValue == "LR")
    #expect(GitgraphDirection.topToBottom.rawValue == "TB")
    #expect(GitgraphDirection.bottomToTop.rawValue == "BT")
  }

  // MARK: - GitgraphCommitType enum values

  @Test("GitgraphCommitType has correct raw values")
  func gitgraphCommitType_rawValues() {
    #expect(GitgraphCommitType.normal.rawValue == 0)
    #expect(GitgraphCommitType.reverse.rawValue == 1)
    #expect(GitgraphCommitType.highlight.rawValue == 2)
    #expect(GitgraphCommitType.merge.rawValue == 3)
    #expect(GitgraphCommitType.cherryPick.rawValue == 4)
  }
}
