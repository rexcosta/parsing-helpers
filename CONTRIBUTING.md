# Contributing to parsing-helpers

## What you need

- macOS 26 or later
- Xcode 26 or later, for Swift 6.2

## Build and test

Open `Package.swift` in Xcode, choose the `ParsingHelpers-Package` scheme and press ⌘U to run all the tests.

From Terminal:

```sh
swift build --build-tests
swift test
```

If the tests don't compile with the Command Line Tools, use Xcode's toolchain: put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the command.

The tests don't need the network. Longer inputs are files in the `Fixtures` folder of each test target.

## Code

`CLAUDE.md` describes the architecture and the rules of the code. `AcceptanceCriteria/` says what each parser must do. If a change alters public behavior, update `README.md` and the acceptance criteria of the module in the same pull request.

## Branches and pull requests

- `main` accepts changes only through a pull request. Nobody pushes to it.
- Start each change on a new branch from the latest `main`. Give the branch a short name that says what it changes, such as `json-parser`.
- Open a pull request. The template asks for a summary, the changes, a test plan and notes.
- A change that needs another change that is not merged yet can start from that change's branch. Set the base of its pull request to that branch. Merge such a stack in order, from the bottom, with **Create a merge commit**. A squash or a rebase merge makes new commits, and the next pull request of the stack does not have them.
- After the merge, delete the branch.

## Commits

- Write the subject as an instruction, such as "Add the JSON parser", in 72 characters or fewer.
- The repository is public, so each commit shows its email address. To keep your own address private, use the noreply address that GitHub gives you: turn on **Keep my email addresses private** in the email settings of your GitHub account, and set that address with `git config user.email`. With that setting, merges in the browser use it too.

## Editor settings

`.editorconfig` gives the style of the files: in Swift, 2 spaces in `Sources` and 4 in `Sources/RtfParser` and the tests; 2 spaces in JSON; and a newline at the end of each file. Xcode 16 and later follow it. Some of the tests have 2 spaces: keep the style of the file that you change.

## Working notes

Git ignores `docs`. Designs and plans that you write while you work can stay there, on your Mac.
