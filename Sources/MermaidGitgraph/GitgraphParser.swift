import Foundation
import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `GitgraphDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` in `gitgraph` mode.
/// It recognises commit, branch, checkout/switch, merge, and cherry-pick
/// statements with their respective property options, and produces structured
/// diagnostics for invalid input.
public struct GitgraphParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `GitgraphDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic messages).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (GitgraphDiagram?, DiagnosticCollection) {
    var state = GitParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct GitParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()

  /// Direction parsed from the declaration line.
  var direction: GitgraphDirection = .leftToRight

  /// All commits produced during parsing, in creation order.
  var commits: [GitgraphCommit] = []

  /// All branches declared during parsing, in creation order.
  var branches: [GitgraphBranch] = []

  /// Branch tracking: branch name -> latest commit ID (head) on that branch.
  var branchHeads: [String: String] = [:]

  /// Set of known branch names (preserving order in `branches` array).
  var knownBranches: Set<String> = []

  /// Current branch name.
  var currentBranch: String = "main"

  /// Sequential commit counter.
  var commitSeq: Int = 0

  /// Set of all commit IDs for duplicate detection.
  var commitIds: Set<String> = []

  /// Map of commit ID -> GitgraphCommit (for cherry-pick/merge validation).
  var commitMap: [String: GitgraphCommit] = [:]

  /// Map of commit ID -> branch name (for cherry-pick validation).
  var commitBranchMap: [String: String] = [:]

  /// Auto-generated commit ID counter.
  var autoIdCounter: Int = 0

  /// Accessibility title.
  var accessibilityTitle: String?

  /// Accessibility description.
  var accessibilityDescription: String?

  init(tokens: [MermaidToken], source: String) {
    self.tokens = tokens.endingWithEOF
    self.source = source
  }

  // MARK: - Token Navigation

  var isAtEnd: Bool {
    position >= tokens.count || current.isEOF
  }

  var current: MermaidToken {
    guard position < tokens.count else {
      return tokens.last ?? MermaidToken(kind: .eof, lexeme: "", range: .empty)
    }
    return tokens[position]
  }

  func peek(ahead offset: Int = 0) -> MermaidToken? {
    let idx = position + offset
    guard idx < tokens.count else { return nil }
    return tokens[idx]
  }

  @discardableResult
  mutating func advance() -> MermaidToken {
    let tok = current
    if position < tokens.count { position += 1 }
    return tok
  }

  mutating func skipTrivia() {
    while !isAtEnd {
      switch current.kind {
      case .whitespace, .lineComment:
        advance()
      default:
        return
      }
    }
  }

  mutating func skipTriviaAndNewlines() {
    while !isAtEnd {
      switch current.kind {
      case .whitespace, .newline, .lineComment, .semicolon:
        advance()
      default:
        return
      }
    }
  }

  mutating func skipToEndOfLine() {
    while !isAtEnd {
      if case .newline = current.kind {
        advance()
        return
      }
      if current.isEOF { return }
      advance()
    }
  }

  // MARK: - Top-level Diagram

  mutating func parseDiagram() -> GitgraphDiagram? {
    let startRange = current.range

    skipTriviaAndNewlines()

    // Skip frontmatter
    if case .frontmatterDelimiter = current.kind {
      advance()
      while !isAtEnd {
        if case .frontmatterDelimiter = current.kind {
          advance()
          break
        }
        advance()
      }
      skipTriviaAndNewlines()
    }

    // Skip directives
    while case .directiveOpen = current.kind {
      while !isAtEnd {
        if case .directiveClose = current.kind {
          advance()
          break
        }
        if case .newline = current.kind { break }
        advance()
      }
      skipTriviaAndNewlines()
    }

    // Expect gitGraph keyword
    guard case .kwGitGraph = current.kind else {
      diagnostics.append(.error(
        "Expected 'gitGraph' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipTrivia()

    // Parse optional direction and/or colon
    parseDirectionDeclaration()

    // Consume rest of declaration line
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      advance()
    }
    if case .newline = current.kind { advance() }

    // Initialize main branch
    knownBranches.insert("main")
    branches.append(GitgraphBranch(name: "main", order: 0, range: startRange))

    // Parse body
    parseBody()

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return GitgraphDiagram(
      direction: direction,
      commits: commits,
      branches: branches,
      currentBranch: currentBranch,
      mainBranchName: "main",
      mainBranchOrder: 0,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  // MARK: - Direction Parsing

  mutating func parseDirectionDeclaration() {
    // Check for direction: LR, TB, BT, or RL (invalid)
    // Patterns: `gitGraph LR:`, `gitGraph TB:`, `gitGraph BT:`, `gitGraph:`, `gitGraph`
    if case .identifier(let text) = current.kind {
      switch text {
      case "LR":
        direction = .leftToRight
        advance()
      case "TB":
        direction = .topToBottom
        advance()
      case "BT":
        direction = .bottomToTop
        advance()
      case "RL":
        diagnostics.append(.error(
          "Gitgraph does not support RL direction",
          at: current.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
        direction = .leftToRight
        advance()
      default:
        break
      }
    }
    // Consume optional colon
    skipTrivia()
    if case .colon = current.kind {
      advance()
    }
  }

  // MARK: - Body Parsing

  mutating func parseBody() {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      switch current.kind {
      case .kwCommit:
        parseCommit()
      case .kwBranch:
        parseBranch()
      case .kwCheckout, .kwSwitch:
        parseCheckout()
      case .kwMerge:
        parseMerge()
      case .kwCherryPick:
        parseCherryPick()
      case .kwAccTitle:
        parseAccTitle()
      case .kwAccDescr:
        parseAccDescr()
      case .kwAccDescrMultiline:
        parseAccDescrMultiline()
      default:
        // Unrecognized statement
        let tok = current
        let lexeme = tok.lexeme
        // Only emit diagnostic if it looks like a keyword attempt (not whitespace/eof)
        if !lexeme.isEmpty && !tok.isEOF {
          diagnostics.append(.error(
            "Unrecognized statement '\(lexeme)'",
            at: tok.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
        }
        skipToEndOfLine()
      }
    }
  }

  // MARK: - Accessibility Parsing

  mutating func parseAccTitle() {
    advance() // consume 'accTitle'
    skipTrivia()
    if case .colon = current.kind { advance() }
    skipTrivia()
    // Collect rest of line as title
    var title = ""
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      title += current.lexeme
      advance()
    }
    accessibilityTitle = title.trimmingCharacters(in: .whitespaces)
  }

  mutating func parseAccDescr() {
    advance() // consume 'accDescr'
    skipTrivia()
    if case .colon = current.kind { advance() }
    skipTrivia()
    // Collect rest of line as description
    var descr = ""
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      descr += current.lexeme
      advance()
    }
    accessibilityDescription = descr.trimmingCharacters(in: .whitespaces)
  }

  mutating func parseAccDescrMultiline() {
    advance() // consume 'accDescr {'
    // Collect until closing brace
    var descr = ""
    while !isAtEnd {
      if case .braceClose = current.kind {
        advance()
        break
      }
      if current.isEOF { break }
      descr += current.lexeme
      advance()
    }
    accessibilityDescription = descr.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // MARK: - Commit Parsing

  mutating func parseCommit() {
    let startRange = current.range
    advance() // consume 'commit'
    skipTrivia()

    var id: String?
    var message: String?
    var tags: [String] = []
    var commitType: GitgraphCommitType?

    // Parse properties until end of line
    parseCommitProperties(id: &id, message: &message, tags: &tags, commitType: &commitType)

    let hasCustomId = id != nil
    let commitId = id ?? generateCommitId()

    // Check for duplicate ID
    if commitIds.contains(commitId) {
      diagnostics.append(.error(
        "Duplicate commit ID '\(commitId)'",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
    }
    commitIds.insert(commitId)

    // Determine parents
    var parents: [String] = []
    if let headId = branchHeads[currentBranch] {
      parents = [headId]
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let commit = GitgraphCommit(
      id: commitId,
      message: message ?? "",
      seq: commitSeq,
      type: commitType ?? .normal,
      tags: tags,
      parents: parents,
      branch: currentBranch,
      customId: hasCustomId,
      customType: commitType,
      range: range
    )

    commits.append(commit)
    commitSeq += 1

    // Track branch head and commit map
    commitBranchMap[commitId] = currentBranch
    commitMap[commitId] = commit
    branchHeads[currentBranch] = commitId
  }

  mutating func parseCommitProperties(
    id: inout String?,
    message: inout String?,
    tags: inout [String],
    commitType: inout GitgraphCommitType?
  ) {
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }

      switch current.kind {
      case .identifier(let text):
        switch text {
        case "id":
          advance() // consume 'id'
          if case .colon = current.kind {
            advance() // consume ':'
          }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            if id != nil {
              diagnostics.append(.warning(
                "Duplicate 'id' property; using last value",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
            }
            id = unquoteString(val)
            advance()
          } else {
            diagnostics.append(.error(
              "Expected string after 'id:'",
              at: current.range,
              code: MermaidDiagnosticCode.syntaxError.rawValue
            ))
          }
        case "msg":
          advance() // consume 'msg'
          if case .colon = current.kind {
            advance() // consume ':'
          }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            if message != nil {
              diagnostics.append(.warning(
                "Duplicate 'msg' property; using last value",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
            }
            message = unquoteString(val)
            advance()
          } else {
            diagnostics.append(.error(
              "Expected string after 'msg:'",
              at: current.range,
              code: MermaidDiagnosticCode.syntaxError.rawValue
            ))
          }
        case "tag":
          advance() // consume 'tag'
          if case .colon = current.kind {
            advance() // consume ':'
          }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            tags.append(unquoteString(val))
            advance()
          } else {
            diagnostics.append(.error(
              "Expected string after 'tag:'",
              at: current.range,
              code: MermaidDiagnosticCode.syntaxError.rawValue
            ))
          }
        case "type":
          advance() // consume 'type'
          if case .colon = current.kind {
            advance() // consume ':'
          }
          skipTrivia()
          if case .identifier(let typeVal) = current.kind {
            if commitType != nil {
              diagnostics.append(.warning(
                "Duplicate 'type' property; using last value",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
            }
            switch typeVal {
            case "NORMAL":
              commitType = .normal
            case "REVERSE":
              commitType = .reverse
            case "HIGHLIGHT":
              commitType = .highlight
            default:
              diagnostics.append(.error(
                "Unknown commit type '\(typeVal)'; expected NORMAL, REVERSE, or HIGHLIGHT",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
              commitType = .normal
            }
            advance()
          } else {
            diagnostics.append(.error(
              "Expected commit type after 'type:'",
              at: current.range,
              code: MermaidDiagnosticCode.syntaxError.rawValue
            ))
          }
        default:
          advance()
        }
      case .stringLiteral(let val):
        // Bare string after commit is shorthand for msg
        if message != nil {
          diagnostics.append(.warning(
            "Duplicate 'msg' property; using last value",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
        }
        message = unquoteString(val)
        advance()
      default:
        advance()
      }
      skipTrivia()
    }
  }

  // MARK: - Branch Parsing

  mutating func parseBranch() {
    let startRange = current.range
    advance() // consume 'branch'
    skipTrivia()

    guard let branchName = consumeName() else {
      diagnostics.append(.error(
        "Expected branch name",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return
    }

    skipTrivia()

    // Parse optional order
    var order: Int?
    if case .identifier(let text) = current.kind, text == "order" {
      advance() // consume 'order'
      if case .colon = current.kind {
        advance() // consume ':'
      }
      skipTrivia()
      if case .integerLiteral(let val) = current.kind {
        order = Int(val)
        advance()
      } else if case .identifier(let val) = current.kind, let intVal = Int(val) {
        order = intVal
        advance()
      } else {
        diagnostics.append(.error(
          "Expected integer after 'order:'",
          at: current.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
      }
    }

    // Check for duplicate branch
    if knownBranches.contains(branchName) {
      diagnostics.append(.error(
        "Branch '\(branchName)' already exists",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    knownBranches.insert(branchName)

    // Set the new branch's head to current branch's head
    if let currentHead = branchHeads[currentBranch] {
      branchHeads[branchName] = currentHead
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let branch = GitgraphBranch(
      name: branchName,
      order: order,
      range: range
    )
    branches.append(branch)

    // Auto-checkout to new branch
    currentBranch = branchName

    skipToEndOfLine()
  }

  // MARK: - Checkout / Switch Parsing

  mutating func parseCheckout() {
    let startRange = current.range
    advance() // consume 'checkout' or 'switch'
    skipTrivia()

    guard let branchName = consumeName() else {
      diagnostics.append(.error(
        "Expected branch name",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return
    }

    // Check branch exists
    if !knownBranches.contains(branchName) {
      diagnostics.append(.error(
        "Branch '\(branchName)' does not exist",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    currentBranch = branchName

    skipToEndOfLine()
  }

  // MARK: - Merge Parsing

  mutating func parseMerge() {
    let startRange = current.range
    advance() // consume 'merge'
    skipTrivia()

    guard let branchName = consumeName() else {
      diagnostics.append(.error(
        "Expected branch name to merge",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return
    }

    skipTrivia()

    // Check branch exists
    guard knownBranches.contains(branchName) else {
      diagnostics.append(.error(
        "Branch '\(branchName)' does not exist",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    // Check not merging into self
    guard branchName != currentBranch else {
      diagnostics.append(.error(
        "Cannot merge branch '\(branchName)' into itself",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    // Check both branches have commits
    let currentHead = branchHeads[currentBranch]
    let targetHead = branchHeads[branchName]

    if currentHead == nil {
      diagnostics.append(.error(
        "Cannot merge: branch '\(currentBranch)' has no commits",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    if targetHead == nil {
      diagnostics.append(.error(
        "Cannot merge: branch '\(branchName)' has no commits",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    // Check both branches don't share the same HEAD
    if currentHead == targetHead {
      diagnostics.append(.error(
        "Cannot merge: branches already share the same HEAD",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      skipToEndOfLine()
      return
    }

    // Parse optional properties: id:, tag:, type:
    var id: String?
    var tags: [String] = []
    var mergeCustomType: GitgraphCommitType?

    parseMergeProperties(id: &id, tags: &tags, mergeType: &mergeCustomType)

    let hasCustomId = id != nil
    let mergeId = id ?? generateCommitId()

    // Check for duplicate ID
    if commitIds.contains(mergeId) {
      diagnostics.append(.error(
        "Duplicate commit ID '\(mergeId)'",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
    }
    commitIds.insert(mergeId)

    // Merge parents: [currentBranchHead, targetBranchHead]
    var parents: [String] = []
    if let ch = currentHead { parents.append(ch) }
    if let th = targetHead { parents.append(th) }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let commit = GitgraphCommit(
      id: mergeId,
      message: "",
      seq: commitSeq,
      type: .merge,
      tags: tags,
      parents: parents,
      branch: currentBranch,
      customId: hasCustomId,
      customType: mergeCustomType,
      range: range
    )

    commits.append(commit)
    commitSeq += 1

    // Track
    commitBranchMap[mergeId] = currentBranch
    commitMap[mergeId] = commit
    branchHeads[currentBranch] = mergeId
  }

  mutating func parseMergeProperties(
    id: inout String?,
    tags: inout [String],
    mergeType: inout GitgraphCommitType?
  ) {
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }

      if case .identifier(let text) = current.kind {
        switch text {
        case "id":
          advance()
          if case .colon = current.kind { advance() }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            if id != nil {
              diagnostics.append(.warning(
                "Duplicate 'id' property; using last value",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
            }
            id = unquoteString(val)
            advance()
          }
        case "tag":
          advance()
          if case .colon = current.kind { advance() }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            tags.append(unquoteString(val))
            advance()
          }
        case "type":
          advance()
          if case .colon = current.kind { advance() }
          skipTrivia()
          if case .identifier(let typeVal) = current.kind {
            if mergeType != nil {
              diagnostics.append(.warning(
                "Duplicate 'type' property; using last value",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
            }
            switch typeVal {
            case "NORMAL": mergeType = .normal
            case "REVERSE": mergeType = .reverse
            case "HIGHLIGHT": mergeType = .highlight
            default:
              diagnostics.append(.error(
                "Unknown commit type '\(typeVal)'",
                at: current.range,
                code: MermaidDiagnosticCode.syntaxError.rawValue
              ))
            }
            advance()
          }
        default:
          advance()
        }
      } else {
        advance()
      }
      skipTrivia()
    }
  }

  // MARK: - Cherry-Pick Parsing

  mutating func parseCherryPick() {
    let startRange = current.range
    advance() // consume 'cherry-pick'
    skipTrivia()

    var sourceCommitId: String?
    var parentId: String?
    var tags: [String] = []
    var hasExplicitTag = false

    // Parse properties until end of line
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }

      if case .identifier(let text) = current.kind {
        switch text {
        case "id":
          advance()
          if case .colon = current.kind { advance() }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            sourceCommitId = unquoteString(val)
            advance()
          }
        case "parent":
          advance()
          if case .colon = current.kind { advance() }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            parentId = unquoteString(val)
            advance()
          }
        case "tag":
          advance()
          if case .colon = current.kind { advance() }
          skipTrivia()
          if case .stringLiteral(let val) = current.kind {
            tags.append(unquoteString(val))
            hasExplicitTag = true
            advance()
          }
        default:
          advance()
        }
      } else {
        advance()
      }
      skipTrivia()
    }

    // Validate id: is required
    guard let sourceCommitId = sourceCommitId else {
      diagnostics.append(.error(
        "cherry-pick requires an id: property",
        at: startRange,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      return
    }

    // Validate source commit exists
    guard let sourceCommit = commitMap[sourceCommitId] else {
      diagnostics.append(.error(
        "Commit '\(sourceCommitId)' not found",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
      return
    }

    // Validate merge commit cherry-pick requires parent:
    if sourceCommit.type == .merge {
      if parentId == nil {
        diagnostics.append(.error(
          "Cherry-picking a merge commit requires a parent: property",
          at: startRange,
          code: MermaidDiagnosticCode.semanticError.rawValue
        ))
        return
      }
      // Validate parent is one of the merge commit's parents
      if let pid = parentId, !sourceCommit.parents.contains(pid) {
        let parentList = sourceCommit.parents.joined(separator: ", ")
        diagnostics.append(.error(
          "Invalid parent '\(pid)' for merge commit '\(sourceCommitId)'; expected one of: \(parentList)",
          at: startRange,
          code: MermaidDiagnosticCode.semanticError.rawValue
        ))
        return
      }
    } else {
      // For non-merge commits, validate not cherry-picking from current branch
      if let sourceBranch = commitBranchMap[sourceCommitId], sourceBranch == currentBranch {
        diagnostics.append(.error(
          "Cannot cherry-pick commit '\(sourceCommitId)' that is already on the current branch",
          at: startRange,
          code: MermaidDiagnosticCode.semanticError.rawValue
        ))
        return
      }
      if parentId != nil {
        // parent: on non-merge commit — warn and ignore
        diagnostics.append(.warning(
          "parent: property is only meaningful for merge commits; ignored",
          at: startRange,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
      }
    }

    // Default tag if none specified
    if !hasExplicitTag {
      if let pid = parentId {
        tags = ["cherry-pick:\(sourceCommitId)|parent:\(pid)"]
      } else {
        tags = ["cherry-pick:\(sourceCommitId)"]
      }
    }

    // Generate cherry-pick commit
    let cpId = generateCommitId()

    // Check for duplicate ID
    if commitIds.contains(cpId) {
      diagnostics.append(.error(
        "Duplicate commit ID '\(cpId)'",
        at: startRange,
        code: MermaidDiagnosticCode.semanticError.rawValue
      ))
    }
    commitIds.insert(cpId)

    // Parents: [currentBranchHead, sourceCommitId]
    var parents: [String] = []
    if let headId = branchHeads[currentBranch] {
      parents.append(headId)
    }
    parents.append(sourceCommitId)

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let commit = GitgraphCommit(
      id: cpId,
      message: "",
      seq: commitSeq,
      type: .cherryPick,
      tags: tags,
      parents: parents,
      branch: currentBranch,
      customId: false,
      customType: nil,
      range: range
    )

    commits.append(commit)
    commitSeq += 1

    commitBranchMap[cpId] = currentBranch
    commitMap[cpId] = commit
    branchHeads[currentBranch] = cpId
  }

  // MARK: - Helpers

  mutating func consumeName() -> String? {
    switch current.kind {
    case .identifier(let text):
      advance()
      return text
    case .text(let text):
      advance()
      return text
    case .stringLiteral(let text):
      advance()
      return unquoteString(text)
    default:
      // Check for keywords that could be used as branch names
      let lexeme = current.lexeme
      if !lexeme.isEmpty && lexeme.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "/" || $0 == "." }) {
        advance()
        return lexeme
      }
      return nil
    }
  }

  mutating func generateCommitId() -> String {
    let id = "auto-\(autoIdCounter)"
    autoIdCounter += 1
    return id
  }

  func unquoteString(_ str: String) -> String {
    var result = str
    if result.hasPrefix("\"") { result = String(result.dropFirst()) }
    if result.hasSuffix("\"") { result = String(result.dropLast()) }
    return result
  }
}
