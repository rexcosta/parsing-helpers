# Mermaid Gitgraph Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 11. Gitgraph Parsing

### 11.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `GitgraphDiagram` | `direction: GitgraphDirection`, `commits: [GitgraphCommit]`, `branches: [GitgraphBranch]`, `currentBranch: String`, `mainBranchName: String`, `mainBranchOrder: Int`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `GitgraphCommit` | `id: String`, `message: String`, `seq: Int`, `type: GitgraphCommitType`, `tags: [String]`, `parents: [String]`, `branch: String`, `customId: Bool`, `customType: GitgraphCommitType?`, `range: SourceRange` | Commit node |
| `GitgraphBranch` | `name: String`, `order: Int?`, `range: SourceRange` | Branch declaration |
| `GitgraphDirection` | enum: `.leftToRight` (LR, default), `.topToBottom` (TB), `.bottomToTop` (BT) | Layout direction (RL not supported) |
| `GitgraphCommitType` | enum: `.normal` (0), `.reverse` (1), `.highlight` (2), `.merge` (3), `.cherryPick` (4) | Commit type |

| ID | Criteria |
|----|----------|
| GIT-01 | The gitgraph parser produces a `GitgraphDiagram` root node containing all parsed commits, branches, and metadata |
| GIT-02 | All gitgraph AST types conform to `Sendable`, `Equatable`, and `Codable` |
| GIT-03 | Every AST node carries a `range` indicating its exact position in the source text |

### 11.2 Declaration and Direction Parsing

| ID | Criteria |
|----|----------|
| GIT-04 | `gitGraph` on its own line declares a gitgraph diagram with default direction `.leftToRight` |
| GIT-05 | `gitGraph LR:` declares a gitgraph diagram with direction `.leftToRight` |
| GIT-06 | `gitGraph TB:` declares a gitgraph diagram with direction `.topToBottom` |
| GIT-07 | `gitGraph BT:` declares a gitgraph diagram with direction `.bottomToTop` |
| GIT-08 | `gitGraph:` (with colon, no direction) declares a gitgraph diagram with default direction `.leftToRight` |
| GIT-09 | `RL` as a direction modifier for gitgraph produces a `syntaxError` diagnostic ("Gitgraph does not support RL direction"); the parser falls back to `.leftToRight` |

### 11.3 Main Branch Initialization

| ID | Criteria |
|----|----------|
| GIT-10 | On initialization, the parser creates a default main branch with name `"main"` (or the value of `mainBranchName` from frontmatter/directive config) |
| GIT-11 | The main branch's display order defaults to `0` (or the value of `mainBranchOrder` from frontmatter/directive config) |
| GIT-12 | The `currentBranch` is set to the main branch name on initialization; no initial commit is created automatically |

### 11.4 Commit Parsing

| ID | Criteria |
|----|----------|
| GIT-13 | A bare `commit` statement creates a new commit on the current branch with auto-generated ID, empty message, type `.normal`, and no tags |
| GIT-14 | `commit id:"custom-id"` creates a commit with the specified custom ID; `customId` is set to `true` |
| GIT-15 | `commit msg:"message text"` creates a commit with the specified message |
| GIT-16 | `commit "message text"` (bare string after `commit`) creates a commit with the specified message; this is shorthand for `msg:"message text"` |
| GIT-17 | `commit tag:"v1.0"` creates a commit with a single tag |
| GIT-18 | Multiple `tag:` properties on a single commit are allowed and additive; `commit tag:"v1.0" tag:"release"` produces `tags: ["v1.0", "release"]` |
| GIT-19 | `commit type:NORMAL` creates a commit with explicit type `.normal`; `customType` is set to `.normal` |
| GIT-20 | `commit type:REVERSE` creates a commit with type `.reverse`; `customType` is set to `.reverse` |
| GIT-21 | `commit type:HIGHLIGHT` creates a commit with type `.highlight`; `customType` is set to `.highlight` |
| GIT-22 | Commit properties may appear in any order: `commit tag:"v1" id:"abc" msg:"init" type:NORMAL` is valid and equivalent to any other ordering |
| GIT-23 | Duplicate non-tag properties on a single commit: the last value wins; a `warning` diagnostic is emitted for the earlier occurrence. `tag:` is always additive (not subject to last-wins) |
| GIT-24 | Each commit's `seq` field is a 0-based sequential integer assigned in order of creation (first commit is seq 0, second is seq 1, etc.) |
| GIT-25 | When auto-generating a commit ID (no `id:` specified), the format is implementation-defined; consumers must not depend on the exact format |

#### Commit Parent Tracking

| ID | Criteria |
|----|----------|
| GIT-26 | The first commit on any branch that has no prior HEAD has `parents: []` (root commit) |
| GIT-27 | A normal commit on a branch that already has a HEAD commit has `parents: [currentHeadId]` (single parent) |
| GIT-28 | Each commit's `branch` field records the name of the branch it was created on |
| GIT-29 | After a commit is created, the current branch's HEAD is updated to the new commit's ID |

### 11.5 Branch Parsing

| ID | Criteria |
|----|----------|
| GIT-30 | `branch feature` creates a new branch named `"feature"` with its HEAD set to the current branch's HEAD commit |
| GIT-31 | `branch "feature/my-branch"` (quoted name) creates a branch with the quoted name; branch names may contain `/`, `.`, and `-` per the pattern `\w([-./\w]*[-\w])?` |
| GIT-32 | `branch feature order:3` creates a branch with display order `3` |
| GIT-33 | After creating a branch, the parser automatically switches `currentBranch` to the new branch (auto-checkout behavior) |
| GIT-34 | Branch names are case-sensitive; `Feature` and `feature` are distinct branches |

#### Branch Edge Cases

| ID | Criteria |
|----|----------|
| GIT-35 | Creating a branch that already exists produces a `semanticError` diagnostic ("Branch '<name>' already exists"); the statement is skipped |
| GIT-36 | Creating a branch when no commits exist on the current branch is valid; the new branch starts with no HEAD commit |
| GIT-37 | Branch names matching gitgraph keywords (`commit`, `branch`, `merge`, `checkout`, `switch`, `cherry-pick`) are valid when quoted: `branch "commit"` creates a branch named `"commit"` |

### 11.6 Checkout / Switch Parsing

| ID | Criteria |
|----|----------|
| GIT-38 | `checkout feature` switches `currentBranch` to `"feature"` |
| GIT-39 | `switch feature` is an alias for `checkout feature` and produces identical behavior |
| GIT-40 | Checking out a non-existent branch produces a `semanticError` diagnostic ("Branch '<name>' does not exist"); `currentBranch` remains unchanged |

### 11.7 Merge Parsing

| ID | Criteria |
|----|----------|
| GIT-41 | `merge feature` creates a merge commit on the current branch with `parents: [currentBranchHead, featureBranchHead]` and `type: .merge` |
| GIT-42 | `merge feature id:"merge-1"` creates a merge commit with a custom ID; `customId` is set to `true` |
| GIT-43 | `merge feature tag:"v2.0"` creates a merge commit with a tag |
| GIT-44 | `merge feature type:REVERSE` creates a merge commit with `customType: .reverse`; the base `type` remains `.merge` |
| GIT-45 | Merge properties (`id:`, `tag:`, `type:`) follow the same syntax and ordering rules as commit properties (GIT-22, GIT-23) |
| GIT-46 | Merging a branch into itself (current branch == target branch) produces a `semanticError` diagnostic ("Cannot merge branch '<name>' into itself"); no merge commit is created |
| GIT-47 | Merging when the current branch or target branch has no commits produces a `semanticError` diagnostic ("Cannot merge: branch '<name>' has no commits"); no merge commit is created |

#### Merge Edge Cases

| ID | Criteria |
|----|----------|
| GIT-48 | Merging a non-existent branch produces a `semanticError` diagnostic ("Branch '<name>' does not exist") |
| GIT-49 | Merging when both branches share the same HEAD commit produces a `semanticError` diagnostic ("Cannot merge: branches already share the same HEAD") |
| GIT-50 | Multiple `tag:` properties on a merge statement are additive, same as commit (GIT-18) |

### 11.8 Cherry-Pick Parsing

| ID | Criteria |
|----|----------|
| GIT-51 | `cherry-pick id:"abc123"` creates a cherry-pick commit on the current branch from the commit with ID `"abc123"` |
| GIT-52 | The cherry-pick commit has `parents: [currentBranchHead, sourceCommitId]` and `type: .cherryPick` |
| GIT-53 | `cherry-pick id:"abc123" tag:"picked"` creates a cherry-pick commit with a custom tag |
| GIT-54 | If no `tag:` is specified on a cherry-pick, the default tag is `"cherry-pick:{sourceCommitId}"` |
| GIT-55 | `cherry-pick id:"abc123" parent:"parent-id"` specifies which parent to use when cherry-picking a merge commit |
| GIT-56 | `id:` is required on cherry-pick statements; a cherry-pick without `id:` produces a `syntaxError` diagnostic ("cherry-pick requires an id: property") |
| GIT-57 | Cherry-pick properties may appear in any order: `cherry-pick tag:"v1" id:"abc" parent:"p1"` is valid |

#### Cherry-Pick Edge Cases

| ID | Criteria |
|----|----------|
| GIT-58 | Cherry-picking a non-existent commit ID produces a `semanticError` diagnostic ("Commit '<id>' not found") |
| GIT-59 | Cherry-picking a commit that is on the current branch produces a `semanticError` diagnostic ("Cannot cherry-pick commit '<id>' that is already on the current branch") |
| GIT-60 | Cherry-picking a merge commit (type `.merge`) without a `parent:` property produces a `semanticError` diagnostic ("Cherry-picking a merge commit requires a parent: property") |
| GIT-61 | Cherry-picking a merge commit with an invalid `parent:` value (not matching either parent) produces a `semanticError` diagnostic ("Invalid parent '<id>' for merge commit '<commitId>'; expected one of: <parent1>, <parent2>") |
| GIT-62 | Duplicate commit IDs (from any source: commit, merge, cherry-pick, or auto-generated) produce a `semanticError` diagnostic ("Duplicate commit ID '<id>'") |
| GIT-63 | Cherry-pick with `parent:` on a non-merge commit: the `parent:` property is ignored; a `warning` diagnostic is emitted ("parent: property is only meaningful for merge commits; ignored") |

### 11.9 Error Handling

| ID | Criteria |
|----|----------|
| GIT-64 | Unrecognized statement keywords in gitgraph mode (not `commit`, `branch`, `checkout`, `switch`, `merge`, `cherry-pick`, or accessibility keywords) produce a `syntaxError` diagnostic and are skipped |
| GIT-65 | Unrecognized commit type value (not `NORMAL`, `REVERSE`, `HIGHLIGHT`) produces a `syntaxError` diagnostic ("Unknown commit type '<value>'; expected NORMAL, REVERSE, or HIGHLIGHT"); the parser falls back to `.normal` |
| GIT-66 | Malformed property syntax (e.g., `id:` with no following string, or `tag:` with no value) produces a `syntaxError` diagnostic; the property is skipped but the statement continues parsing remaining properties |
| GIT-67 | An `order:` value that is not a valid non-negative integer produces a `syntaxError` diagnostic ("Expected integer after 'order:'"); the order defaults to `nil` |

---


### 19.6 Gitgraph Test Cases

#### TC-GIT-01: Minimal Gitgraph

```mermaid
gitGraph
    commit
    commit
    commit
```

**Expected AST:** `GitgraphDiagram(direction: .leftToRight)`. Three commits on `"main"` with auto-generated IDs. Parent chain: `[[], [c0.id], [c1.id]]`. `currentBranch: "main"`.
**Expected Diagnostics:** None

---

#### TC-GIT-02: Direction Variant (TB)

```mermaid
gitGraph TB:
    commit
```

**Expected AST:** `GitgraphDiagram(direction: .topToBottom)`. One commit on main.
**Expected Diagnostics:** None

---

#### TC-GIT-03: Commit with All Properties

```mermaid
gitGraph
    commit id:"initial" msg:"Initial commit" tag:"v0.1" type:HIGHLIGHT
```

**Expected AST:** One commit: `id: "initial"`, `message: "Initial commit"`, `tags: ["v0.1"]`, `type: .highlight`, `customId: true`, `customType: .highlight`.
**Expected Diagnostics:** None

---

#### TC-GIT-04: Commit with Bare String Message

```mermaid
gitGraph
    commit "First commit"
    commit msg:"Second commit"
```

**Expected AST:** Two commits: first with `message: "First commit"`, second with `message: "Second commit"`. Both on main.
**Expected Diagnostics:** None

---

#### TC-GIT-05: Multiple Tags on Single Commit

```mermaid
gitGraph
    commit tag:"v1.0" tag:"release" tag:"stable"
```

**Expected AST:** One commit with `tags: ["v1.0", "release", "stable"]`.
**Expected Diagnostics:** None

---

#### TC-GIT-06: Branch and Auto-Checkout

```mermaid
gitGraph
    commit
    branch feature
    commit
```

**Expected AST:** Two commits. First on `"main"`, second on `"feature"`. `currentBranch: "feature"` after branch creation.
**Expected Diagnostics:** None

---

#### TC-GIT-07: Branch with Order

```mermaid
gitGraph
    commit
    branch feature order:2
    commit
    branch hotfix order:1
    commit
```

**Expected AST:** Three branches: `main(order: 0)`, `feature(order: 2)`, `hotfix(order: 1)`. Three commits on main, feature, hotfix respectively.
**Expected Diagnostics:** None

---

#### TC-GIT-08: Checkout and Switch

```mermaid
gitGraph
    commit
    branch feature
    commit
    checkout main
    commit
    switch feature
    commit
```

**Expected AST:** Four commits. Commit 1 on main, commit 2 on feature, commit 3 on main (after checkout), commit 4 on feature (after switch).
**Expected Diagnostics:** None

---

#### TC-GIT-09: Simple Merge

```mermaid
gitGraph
    commit
    branch feature
    commit
    checkout main
    merge feature
```

**Expected AST:** Three commits (2 normal + 1 merge). Merge commit on main with `parents: [mainHead, featureHead]`, `type: .merge`.
**Expected Diagnostics:** None

---

#### TC-GIT-10: Merge with Properties

```mermaid
gitGraph
    commit
    branch feature
    commit
    checkout main
    merge feature id:"merge-1" tag:"v2.0" type:REVERSE
```

**Expected AST:** Merge commit with `id: "merge-1"`, `tags: ["v2.0"]`, `type: .merge`, `customType: .reverse`, `customId: true`.
**Expected Diagnostics:** None

---

#### TC-GIT-11: Cherry-Pick

```mermaid
gitGraph
    commit id:"base"
    branch feature
    commit id:"feat-1"
    checkout main
    cherry-pick id:"feat-1"
```

**Expected AST:** Two normal commits + one cherry-pick commit. Cherry-pick on main with `parents: [mainHead, "feat-1"]`, `type: .cherryPick`, default tag `"cherry-pick:feat-1"`.
**Expected Diagnostics:** None

---

#### TC-GIT-12: Cherry-Pick with Custom Tag

```mermaid
gitGraph
    commit id:"base"
    branch feature
    commit id:"feat-1"
    checkout main
    cherry-pick id:"feat-1" tag:"picked"
```

**Expected AST:** Cherry-pick commit with `tags: ["picked"]` (overrides default).
**Expected Diagnostics:** None

---

#### TC-GIT-13: Cherry-Pick of Merge Commit with Parent

```mermaid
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
```

**Expected AST:** Cherry-pick of merge commit `"m1"` specifying `parent: "c1"`. Cherry-pick tag defaults to `"cherry-pick:m1|parent:c1"`.
**Expected Diagnostics:** None

---

#### TC-GIT-14: Complex Multi-Branch Workflow

```mermaid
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
```

**Expected AST:** Seven commits across three branches. Merge `dm1` on develop (parents: [d1, f2]), merge `mm1` on main (parents: [c2, dm1]) with tag `"v1.0"`.
**Expected Diagnostics:** None

---

#### TC-GIT-15: Error — Duplicate Branch

```mermaid
gitGraph
    commit
    branch feature
    commit
    branch feature
```

**Expected AST:** Best-effort: two commits, one branch `"feature"`. Second `branch feature` skipped.
**Expected Diagnostics:** `[error(semanticError): "Branch 'feature' already exists"]`

---

#### TC-GIT-16: Error — Checkout Non-Existent Branch

```mermaid
gitGraph
    commit
    checkout nonexistent
```

**Expected AST:** Best-effort: one commit, `currentBranch: "main"` (unchanged).
**Expected Diagnostics:** `[error(semanticError): "Branch 'nonexistent' does not exist"]`

---

#### TC-GIT-17: Error — Merge Branch Into Itself

```mermaid
gitGraph
    commit
    merge main
```

**Expected AST:** Best-effort: one commit, no merge commit produced.
**Expected Diagnostics:** `[error(semanticError): "Cannot merge branch 'main' into itself"]`

---

#### TC-GIT-18: Error — Cherry-Pick Without ID

```mermaid
gitGraph
    commit
    cherry-pick tag:"v1"
```

**Expected AST:** Best-effort: one commit, no cherry-pick commit produced.
**Expected Diagnostics:** `[error(syntaxError): "cherry-pick requires an id: property"]`

---

#### TC-GIT-19: Empty Gitgraph

```mermaid
gitGraph
```

**Expected AST:** `GitgraphDiagram(direction: .leftToRight, commits: [], branches: [main], currentBranch: "main")`.
**Expected Diagnostics:** None

---

#### TC-GIT-20: Accessibility Statements

```mermaid
gitGraph
    accTitle: Git History
    accDescr: Shows the branching and merging history
    commit
    branch feature
    commit
    checkout main
    merge feature
```

**Expected AST:** `GitgraphDiagram` with `accessibilityTitle: "Git History"`, `accessibilityDescription: "Shows the branching and merging history"`. Three commits (2 normal + 1 merge).
**Expected Diagnostics:** None

---

