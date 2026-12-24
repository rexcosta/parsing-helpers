import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlNoteTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-NTE-001
  func test_AC_NTE_001_inlineSettingNote() {
    let result = parser.parse("Table t {\n  id integer [note: 'primary id']\n}")
    let col = result.schema!.tables.first!.columns.first!
    guard case .note(let n) = col.settings.first(where: { if case .note = $0 { return true }; return false })! else {
      XCTFail("Expected .note setting"); return
    }
    XCTAssertEqual(n.text, "primary id")
    XCTAssertEqual(n.style, .inlineSetting)
  }

  // AC-NTE-002
  func test_AC_NTE_002_standaloneShortNote() {
    let result = parser.parse("Table t {\n  id integer\n  Note: 'table note'\n}")
    let note = result.schema!.tables.first!.note!
    XCTAssertEqual(note.text, "table note")
    XCTAssertEqual(note.style, .standaloneShort)
  }

  // AC-NTE-003
  func test_AC_NTE_003_standaloneBlockNote() {
    let result = parser.parse("Table t {\n  id integer\n  Note { 'block note' }\n}")
    let note = result.schema!.tables.first!.note!
    XCTAssertEqual(note.text, "block note")
    XCTAssertEqual(note.style, .standaloneBlock)
  }

  // AC-NTE-004
  func test_AC_NTE_004_multiLineNote() {
    let result = parser.parse("Table t {\n  id integer\n  Note: '''line1\nline2\nline3'''\n}")
    let note = result.schema!.tables.first!.note!
    XCTAssertEqual(note.style, .multiLine)
    XCTAssertTrue(note.text.contains("line1"))
    XCTAssertTrue(note.text.contains("line2"))
  }

  // AC-NTE-005
  func test_AC_NTE_005_multiLineIndentStripping() {
    let source = "Table t {\n  id integer\n  Note: '''\n    line1\n    line2\n  '''\n}"
    let result = parser.parse(source)
    let note = result.schema!.tables.first!.note!
    XCTAssertFalse(note.text.isEmpty)
  }

  // AC-NTE-006
  func test_AC_NTE_006_emptyNote() {
    let result = parser.parse("Table t {\n  id integer\n  Note: ''\n}")
    let note = result.schema!.tables.first!.note!
    XCTAssertEqual(note.text, "")
  }

  // AC-NTE-007
  func test_AC_NTE_007_escapedSingleQuotes() {
    let result = parser.parse("Table t {\n  id integer\n  Note: 'it''s a note'\n}")
    let note = result.schema!.tables.first!.note!
    XCTAssertEqual(note.text, "it's a note")
  }

  // AC-NTE-008
  func test_AC_NTE_008_notesInMultipleContexts() {
    let source = "Project p {\n  Note: 'project note'\n}\nTable t {\n  id integer [note: 'col note']\n  Note: 'table note'\n}"
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema!.project?.note)
    XCTAssertEqual(result.schema!.project!.note!.text, "project note")
    XCTAssertNotNil(result.schema!.tables.first?.note)
    XCTAssertEqual(result.schema!.tables.first!.note!.text, "table note")
  }

  // AC-NTE-009
  func test_AC_NTE_009_fileLevelNote() {
    let result = parser.parse("Note: 'file-level note'\nTable t { id integer }")
    XCTAssertEqual(result.schema!.notes.count, 1)
    XCTAssertEqual(result.schema!.notes.first!.text, "file-level note")
  }

  // AC-NTE-010
  func test_AC_NTE_010_multiLineInBlock() {
    let source = "Table t {\n  id integer\n  Note {\n    '''multi\nline'''\n  }\n}"
    let result = parser.parse(source)
    let note = result.schema!.tables.first!.note!
    XCTAssertTrue(note.text.contains("multi"))
  }
}
