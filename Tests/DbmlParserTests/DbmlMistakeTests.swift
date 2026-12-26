import XCTest

/// Texts with mistakes, each with all of its messages and with all that is left of its definitions.
final class DbmlMistakeTests: XCTestCase {
  /// Each `^` stands where a message begins, and is no part of the text.
  private func check(_ texts: [(text: String, messages: [String], definitions: [String])], line: UInt = #line) {
    for (marked, messages, definitions) in texts {
      let parts = marked.split(separator: "^", omittingEmptySubsequences: false), text = parts.joined()
      let marks = parts.dropLast().indices.map { parts[...$0].joined().utf8.count }
      let outline = DbmlOutline(text)
      XCTAssertEqual(outline.messages, messages, marked, line: line)
      XCTAssertEqual(outline.offsets.sorted(), marks, marked, line: line)
      XCTAssertEqual(outline.definitions, definitions, marked, line: line)
    }
  }

  /// The whole block is left out, and there is one message for it. The next definition is read.
  func test_AC_ERR_013_noNameOrNoBrace() {
    let texts = [
      ("Table ^{ id int }", "Expected table name «{»"), ("Table a ^x { id int }", "Expected '{' after Table declaration «x»"),
      ("Table a\n^", "Expected '{' after Table declaration «Enum»"), ("Table\n^", "Expected table name «Enum»"),
      ("Enum ^{ a }", "Expected enum name «{»"), ("Enum e ^x { a }", "Expected '{' after Enum declaration «x»"),
      ("TableGroup ^{ a }", "Expected TableGroup name «{»"), ("TableGroup g ^x { a }", "Expected '{' after TableGroup declaration «x»"),
      ("TablePartial ^{ a int }", "Expected TablePartial name «{»"),
      ("TablePartial p ^x { a int }", "Expected '{' after TablePartial declaration «x»"),
      ("Project p ^x { a: 'b' }", "Expected '{' after Project «x»"), ("Project\n^", "Expected '{' after Project «Enum»"),
      ("Records ^{ 1 }", "Expected table name «{»"), ("Records t ^x\n{ 1 }", "Expected '{' after Records «x»"),
      ("Note n ^x { 'a' }", "Expected ':' or '{' after Note «x»"), ("Note\n^", "Expected ':' or '{' after Note «Enum»"),
      ("Ref r ^x { a.b > c.d }", "Expected ':' or '{' after Ref «x»"), ("Ref r\n^", "Expected ':' or '{' after Ref «Enum»"),
      ("Ref\n^", "Expected Ref definition «Enum»"), ("Ref ^- a.b > c.d", "Expected Ref definition «-»"),
      ("Ref { ^}", "Expected endpoint in Ref definition «}»"), ("Ref:\n^", "Expected endpoint in Ref definition «Enum»"),
      ("Note:\n^", "Unexpected token 'Enum' «Enum»"),
    ]
    check(texts.map { ($0 + ($0.hasSuffix("^") ? "" : "\n") + "Enum b { c }", [$1], ["Enum b {c}"]) })
  }

  /// Behind a text that is no definition, the next one begins in a new line, or behind the braces of the text.
  func test_AC_ERR_006_nextDefinition() {
    let unexpected = "Unexpected token 'x' «x»", e = "Enum e {a}"
    check([
      ("^x {\n a\n}\nEnum e { a }", [unexpected], [e]), ("^x { a } Enum e { a }", [unexpected], [e]), ("^x {\n a\n b int\nEnum e { a }", [unexpected], [e]),
      ("^x { a } Ref: a.b > c.d", [unexpected], ["Ref: a.(b) > c.(d)"]), ("^x { a } y\nEnum e { a }", [unexpected], [e]),
      ("^x { a }\n^y\nEnum e { a }", [unexpected, "Unexpected token 'y' «y»"], [e]), ("^x (a)\ny\nEnum e { a }", [unexpected], [e]),
      ("^x [a)]\nEnum e { a }", [unexpected], [e]), ("^$\nEnum e { a }", ["Unexpected character '$' «$»"], [e]),
      ("^x { a }\n^{ b }\nEnum e { a }", [unexpected, "Unexpected token '{' «{»"], [e]),
      ("^x { a }\n^( b )\nEnum e { a }", [unexpected, "Unexpected token '(' «(»"], [e]),
      ("^x\nref: a.b > c.d", [unexpected], ["Ref: a.(b) > c.(d)"]), ("^x\nNote: 'a'", [unexpected], ["Note -: a"]),
      ("^x, Note: 'a'\nEnum e { a }", [unexpected], [e]), ("^x\nProject { a: 'b' }", [unexpected], ["Project - {a: 'b'}"]),
      ("^x\nTable s.t as u [note: 'n'] { a int }", [unexpected], ["Table s.t as u [note: 'n'] {a int; note: n}"]),
      ("^x\nRecords t(a) { 1 }", [unexpected], ["Records t(a) {1.0}"]),
      // The start of a definition that is none
      ("^x\nNote y", [unexpected], []), ("^x\nRef a.b > c.d", [unexpected], []), ("^x\nProject: a", [unexpected], []),
      ("^x\nTable t.: { a int }", [unexpected], []), ("^x\nTable t as: { a int }", [unexpected], []), ("^x\nTable t(a { b int }", [unexpected], []),
    ])
  }

  /// The words of the definitions can be names too. Only a whole definition in a new line ends a block without a `}`.
  func test_AC_ERR_019_wordsInABlock() {
    check([
      ("Table Table { a int }", [], ["Table Table {a int}"]), ("Table t { a int\nEnum e^.{ a }\n b int }", ["Unexpected token '.' «.»"], ["Table t {a int; Enum e; b int}"]),
      ("Table t { a int\nTable u int^\n b int }", ["Expected column type after column name 'int' «\n»"], ["Table t {a int; Table u; b int}"]),
      ("Table t { a int\n^Table u\n{ b int }", ["Expected '}' to close Table block «Table»"], ["Table t {a int}", "Table u {b int}"]),
      ("Enum e { a\nTable\nRef\nNote\n b }", [], ["Enum e {a; Table; Ref; Note; b}"]), ("TableGroup g { a\nEnum\nTable }", [], ["TableGroup g {a; Enum; Table}"]),
      ("TableGroup restrict { action\n cascade\n null\n true }", [], ["TableGroup restrict {action; cascade; null; true}"]),
      ("Table cascade { no int\n true bool\n null int\n FALSE int }", [], ["Table cascade {no int; true bool; null int; FALSE int}"]),
      ("Table t { a int\nNote: 'x'\n b int\n^Note y { 'z' }", ["Expected '}' to close Table block «Note»"], ["Table t {a int; b int; note: x}", "Note y: z"]),
      ("Table t { a int [note: 'x'^\n^Enum e { a }", ["Expected ']' «\n»", "Expected '}' to close Table block «Enum»"], ["Table t {a int [note: x]}", "Enum e {a}"]),
    ])
  }

  /// A setting or a part of a block that does not fit is left out, and nothing else.
  func test_AC_ERR_020_partsThatDoNotFit() {
    check([
      ("Table t { a int\n checks { ^a [b]\n `c` } }", ["Unexpected token 'a' «a»"], ["Table t {a int; `c`}"]),
      ("Table t { a int\n checks { `c` ^x\n `d` [a: 'b'] } }", ["Unexpected token 'x' «x»"], ["Table t {a int; `c`; `d`}"]),
      ("Table t { a int\n `c` [a: 'b', name: 'n'] }", [], ["Table t {a int; `c` [name: n]}"]),
      ("Enum e { a [color: #fff, note: 'n'] }", [], ["Enum e {a [note: n]}"]),
      ("Ref: a.b > c.d [color: #fff, delete: cascade]", [], ["Ref: a.(b) > c.(d) [delete: cascade]"]),
      ("Ref: a.b > c.d [delete: no, update: restrict]", [], ["Ref: a.(b) > c.(d) [delete: noAction, update: restrict]"]),
      ("Ref: a.b > c.d [delete: ^id integer, update: cascade]", ["Invalid referential action 'id' «id»"], ["Ref: a.(b) > c.(d) [delete: cascade, update: cascade]"]),
      ("Table t { a int [not ^^b, pk] }", ["Expected ',' between settings «b»", "Unknown column setting 'b' «b»"], ["Table t {a int [not null, pk]}"]),
      ("Table t { a int unique unique pk\n unique null\n pk varchar }", [], ["Table t {a int [unique, unique, pk]; unique null; pk varchar}"]),
      ("Table t { a int pk int }", [], ["Table t {a int; pk int}"]),
      ("Project p { ^a }", ["Unexpected token 'a' «a»"], ["Project p {}"]), ("Project p { ^a 'b'\n c: 'd' }", ["Unexpected token 'a' «a»"], ["Project p {c: 'd'}"]),
      ("Note {^{ a }\n\n^'b' }", ["Unexpected token '{' «{»", "Unexpected token ''b'' «'b'»"], []), ("Note:^", ["Unexpected end of the text «»"], []),
      ("Table t { a int [default: -^\n] }", ["Unexpected end of the line «\n»"], ["Table t {a int}"]),
      ("Table t { ^$ a int }", ["Unexpected character '$' «$»"], ["Table t {a int}"]),
      ("TablePartial\np { a int }\nTable t { ~p }", [], ["Table t {~p}", "TablePartial p {a int}"]),
    ])
  }

  /// A partial has no records and does not use other partials.
  func test_AC_ERR_020_recordsInAPartial() {
    check([
      ("TablePartial p { a int\n Records ^{ 1 }\n ^~q\n b int }", ["Expected column type after column name 'Records' «{»", "Unexpected token '~' «~»"], ["TablePartial p {a int; b int}"]),
    ])
  }

  /// A word without quotes is no value, unless its enum is in front of it.
  func test_AC_REC_012_values() {
    check([
      ("Table t { a int\n Records {\n ^active, 1\n e.active, ^#fff\n ^^#fff\n } }",
       ["Unexpected token 'active' «active»", "Unexpected token '#fff' «#fff»", "Unexpected token '#fff' «#fff»", "Record row has 1 values, expected 2 «#fff»"],
       ["Table t {a int; Records {null, 1.0; 'active', null; null}}"]),
      ("Records t {\n -5, +2, --1, .5\n true, null, `now()`, \"x\"\n ^, , 'a'\n }", ["Record row has 3 values, expected 4 «, , 'a'»"],
       ["Records t {-5.0, 2.0, 1.0, 0.5; true, null, `now()`, 'x'; null, null, 'a'}"]),
      ("Table t {\n id int\n Records x\n b int\n}", [], ["Table t {id int; Records x; b int}"]),
      ("Table t {\n id int\n Records (id) ^x\n b int\n}", ["Expected '{' after Records «x»"], ["Table t {id int; b int}"]),
      ("Table t {\n id int\n Records (id) ^x { 1 }\n b int\n}", ["Expected '{' after Records «x»"], ["Table t {id int; b int}"]),
    ])
  }

  /// A dot belongs to a name only if there is a name on both sides.
  func test_AC_ERR_007_dots() {
    let expected = "Expected 'table.column' or 'schema.table.column'"
    check([
      ("Table t { a ^s.b.c.d\n b s.int\n c \"\"\n }", ["Expected 'type' or 'schema.type' after column name 'a' «s»"], ["Table t {b s.int; c }"]),
      ("Table t { a b. c\n d ^. e\n f ^.g\n h int }", ["Expected column type after column name 'd' «.»", "Expected column type after column name 'f' «.»"], ["Table t {a b.c; h int}"]),
      ("TableGroup g { a^.\n b }", ["Unexpected token '.' «.»"], ["TableGroup g {a; b}"]), ("TableGroup g { core. b }", [], ["TableGroup g {core.b}"]),
      ("Ref: ^a^. > b.c", ["\(expected) «a»", "Expected relationship operator (<, >, -, <>) «.»"], []),
      ("Ref: ^a > b.c", ["\(expected) «a»"], ["Ref: a.() > b.(c)"]), ("Ref: ^a.b.c.d > e.f", ["\(expected) «a.b.c.d»"], []),
      ("Ref: ^a > ^(b)", ["\(expected) «a»", "Expected right endpoint in Ref definition «(»"], []),
      ("Ref: ^a.( ^> c.d", ["Expected ')' «>»", "\(expected) «a.(»"], ["Ref: a.() > c.(d)"]),
      ("Table t { a int [ref: > b] }", [], ["Table t {a int [ref: > t.(b)]}", "Ref: t.(a) > t.(b)"]),
      ("Table t { a int [ref: > ^b.c.d.e] }", ["\(expected) «b.c.d.e»"], ["Table t {a int}"]),
      ("TablePartial p { a int }\nRef: ^a > b.c", ["\(expected) «a»"], ["TablePartial p {a int}", "Ref: a.() > b.(c)"]),
      ("Table t [note: \"a\".b, color: \"x\"] { a int }", [], ["Table t [note: b, color: 'x'] {a int}"]),
      ("Table t { a int [default: \"b\".c, note: \"d\"] }", [], ["Table t {a int [default: 'c', note: d]}"]),
    ])
  }

  /// A text can be in any kind of quotes, or a word, a number or a color without them. The lexer has reported other characters.
  func test_AC_ERR_022_texts() {
    check([
      ("Note: `a`", [], ["Note -: a"]), ("Note: 5", [], ["Note -: 5"]), ("Note: .5", [], ["Note -: .5"]), ("Note: #fff", [], ["Note -: #fff"]),
      ("Note: word", [], ["Note -: word"]), ("Note: ^\\", ["Unexpected character '\\' «\\»"], ["Note -: \\"]),
      ("Project p { a: ^\\ }", ["Unexpected character '\\' «\\»"], ["Project p {a: \\}"]),
      ("Table t { a int [note: 5, default: ^\\] }", ["Unexpected character '\\' «\\»"], ["Table t {a int [note: 5, default: '\\']}"]),
      ("Table t { a int\n indexes { a [name: ^\\] } }", ["Unexpected character '\\' «\\»"], ["Table t {a int; index (a) [name: \\]}"]),
      ("TableGroup g [color: .5] { a }", [], ["TableGroup g [color: .5] {a}"]),
    ])
  }

  /// A list that is not closed, or closed with the wrong bracket, takes nothing from the text behind it.
  func test_AC_ERR_018_wrongBrackets() {
    let e = "Enum e {a}"
    check([
      ("Table t { a int [not ^)null]\n b int }", ["Unexpected token ')' «)»"], ["Table t {a int [not null, null]; b int}"]),
      ("Table t { a int [pk^^)\n b int }", ["Expected ']' «)»", "Unexpected token ')' «)»"], ["Table t {a int [pk]; b int}"]),
      ("Table t { a varchar(10^^]\n b int }", ["Expected ')' «]»", "Unexpected token ']' «]»"], ["Table t {a varchar(10); b int}"]),
      ("Table t { a varchar(10 ^[pk]\n b int }", ["Expected ')' «[»"], ["Table t {a varchar(10) [pk]; b int}"]),
      ("Table t { a int\n indexes { (a, b^^] \n c } }", ["Expected ')' «]»", "Unexpected token ']' «]»"], ["Table t {a int; index (a, b); index (c)}"]),
      ("Table t { a int\n indexes { (a, b ^[unique]\n c } }", ["Expected ')' «[»"], ["Table t {a int; index (a, b) [unique]; index (c)}"]),
      ("Ref: t.(a, b^^] > u.(a, b)", ["Expected ')' «]»", "Expected relationship operator (<, >, -, <>) «]»"], []),
      ("Ref: ^t.(^[) > u.(a)", ["Unexpected token '[' «[»", "Expected 'table.column' or 'schema.table.column' «t.([)»"], ["Ref: t.() > u.(a)"]),
      ("Ref: t.(a ^[) > u.(a ])", ["Unexpected token '[' «[»"], ["Ref: t.(a) > u.(a)"]),
      ("Ref: t.(a, ^`b`) > u.(a, b)", ["Unexpected token '`b`' «`b`»"], ["Ref: t.(a) > u.(a, b)"]),
      ("Ref: a.(b ^^(c) > d.e", ["Expected ')' «(»", "Expected relationship operator (<, >, -, <>) «(»"], []),
      ("Records t(a^^: { 1 }", ["Expected ')' «:»", "Expected '{' after Records «:»"], []),
      ("Table t { a int [ref: > ^b.(^^^[), pk]\n c int }", [
        "Expected ')' «[»", "Expected 'table.column' or 'schema.table.column' «b.(»", "Expected ']' «[»", "Unexpected token '[' «[»",
      ], ["Table t {a int [ref: > b.()]; c int}", "Ref: t.(a) > b.()"]),
      ("Table t { a int [default: ^((b), pk]\n c int }", ["Unexpected token '(' «(»"], ["Table t {a int [pk]; c int}"]),
      ("Table t { a int [^^[pk]\n b int }", ["Expected ']' «[»", "Unexpected token '[' «[»"], ["Table t {a int; b int}"]),
      ("Table t { a int [pk]^]\n b int }", ["Unexpected token ']' «]»"], ["Table t {a int [pk]; b int}"]),
      ("Table t { ^{[[} a int }\nEnum e { a }", ["Unexpected token '{' «{»"], ["Table t {a int}", e]),
      ("Table t { ^( a int }\nEnum e { a }", ["Unexpected token '(' «(»"], ["Table t {a int}", e]),
      ("Table t { ^) a int }\nEnum e { a }", ["Unexpected token ')' «)»"], ["Table t {a int}", e]),
      ("Table t { ^[ } a int }\nEnum e { a }", ["Unexpected token '[' «[»"], ["Table t {}", e]),
      ("Table t { ^[ { ] } a int }\nEnum e { a }", ["Unexpected token '[' «[»"], ["Table t {a int}", e]),
      ("Table t { a int } ^}\nEnum e { a }", ["Unexpected token '}' «}»"], ["Table t {a int}", e]),
      ("Ref: ^[{]}\nEnum e { a }", ["Expected endpoint in Ref definition «[»"], [e]),
    ])
    check(["<", ">", "-", "<>"].map { ("Ref: a.(b ^\($0) c.d", ["Expected ')' «\($0)»"], ["Ref: a.(b) \($0) c.(d)"]) })
    check([("Ref: a.(b ^?> c.d", ["Expected ')' «?»"], ["Ref: a.(b) > c.(d)"])])
  }

  /// Behind a comma or the open bracket, a list without its `]` goes on in the next line, if this one begins like a setting.
  func test_AC_ERR_018_nextLine() {
    check([
      ("Table t { a int [note: 'x'\n]\n b int }", [], ["Table t {a int [note: x]; b int}"]),
      ("Table t { a int [pk,\n unique\n]\n b int }", [], ["Table t {a int [pk, unique]; b int}"]),
      ("Enum e { a [\n note: 'x'^\n b }", ["Expected ']' «\n»"], ["Enum e {a [note: x]; b}"]),
      ("Table t { a int [\n pk^\n b int }", ["Expected ']' «\n»"], ["Table t {a int [pk]; b int}"]),
      ("Table t { a int [\n pk,\n unique,^\n b int }", ["Expected ']' «\n»"], ["Table t {a int [pk, unique]; b int}"]),
      ("Table t { a int [\n primary key,\n not null^\n b int }", ["Expected ']' «\n»"], ["Table t {a int [pk, not null]; b int}"]),
      ("Table t { a int [ref: > b.(x,\n y), pk^\n c int }", ["Expected ']' «\n»"], ["Table t {a int [ref: > b.(x, y), pk]; c int}", "Ref: t.(a) > b.(x, y)"]),
      ("Table t { a int [pk,^\n ^'x'\n b int }", ["Expected ']' «\n»", "Unexpected token ''x'' «'x'»"], ["Table t {a int [pk]; b int}"]),
      ("Table t { a int [^(b)^\n pk^\n }", ["Unknown column setting '(' «(»", "Expected ']' «\n»", "Expected column type after column name 'pk' «\n»"], ["Table t {a int}"]),
      ("Table t { a int\n indexes { (a,\n b,^\n c } }", ["Expected ')' «\n»"], ["Table t {a int; index (a, b); index (c)}"]),
      ("Table t { a int\n indexes { (a^\n b\n c } }", ["Expected ')' «\n»"], ["Table t {a int; index (a); index (b); index (c)}"]),
    ])
  }

  /// The brackets of an array have no space in front and at most a number in them. The ones behind an index column are its order.
  func test_AC_COL_023_brackets() {
    check([
      ("Table t { a int[]\n b int[3][4] [pk]\n c int[pk] }", [], ["Table t {a int[]; b int[3][4] [pk]; c int [pk]}"]),
      ("Table t { a int[^3 pk] }", ["Unknown column setting '3' «3»"], ["Table t {a int}"]),
      ("Table t { a int[^2 ^}", ["Unknown column setting '2' «2»", "Expected ']' «}»"], ["Table t {a int}"]),
      ("Table t { a decimal(10\n,2)\n b decimal(10 byte, -2, + 3)\n c decimal(10\nbyte) }", [], ["Table t {a decimal(10, 2); b decimal(10 byte, -2, + 3); c decimal(10 byte)}"]),
      ("Table t { a varchar(10)^() }", ["Unexpected token '(' «(»"], ["Table t {a varchar(10)}"]),
      ("Table t { a int\n indexes { (a [asc], b [DESC]) [unique]\n a b [unique]\n c } }", [], ["Table t {a int; index (a, b) [unique]; index (a, b) [unique]; index (c)}"]),
      ("Table t { a int\n indexes { (a ^[pk]) } }", ["Unexpected token '[' «[»"], ["Table t {a int; index (a)}"]),
      ("Table t { a int\n indexes { (a ^[asc b]) } }", ["Unexpected token '[' «[»"], ["Table t {a int; index (a)}"]),
      ("Table t { a int\n indexes { (a ^(asc)) } }", ["Unexpected token '(' «(»"], ["Table t {a int; index (a)}"]),
      ("Table t { a int\n indexes { ((a))\n (lower^(a)) } }", ["Unexpected token '(' «(»"], ["Table t {a int; index (a); index (lower)}"]),
    ])
  }

  /// Between the parts of a definition there can be a line break, `↵`, or a comment with one.
  func test_AC_CMT_007_lineBreaksBetweenAllParts() {
    let texts = [
      "Project↵p↵{↵a:↵'b'\nNote↵:↵'n'↵}",
      "Table↵s.t↵as↵x↵[↵note↵:↵'n'↵,↵headercolor↵:↵#fff↵]↵{↵id int↵[↵pk↵,↵not↵null↵,↵primary↵key↵,↵default↵:↵1↵]\nNote↵{↵'m'↵}\nindexes↵{↵(↵id↵,↵b↵)↵[↵name↵:↵'i'↵]↵}↵}",
      "Table t {↵a int\nRecords↵(↵a↵)↵{↵1↵}\nchecks↵{↵`a`↵[↵name↵:↵'n'↵]↵}↵}", "TablePartial↵p↵[↵note↵:↵'n'↵]↵{↵a int↵}",
      "Enum↵e↵as↵x↵{↵a↵[↵note↵:↵'n'↵]↵}", "TableGroup↵g↵[↵color↵:↵#fff↵]↵{↵a↵}", "Records↵t↵(↵a↵,↵b↵)↵{↵1, 2↵}",
      "Ref↵r↵{↵a.b↵>↵c.d↵[↵delete↵:↵set↵null↵,↵update↵:↵no↵action↵]↵}", "Ref↵r↵:↵a.b > c.d", "Ref↵:↵a.b > c.d [delete: set↵default]",
      "Note↵n↵{↵'a'↵}", "Note↵n↵:↵'a'", "Note↵:↵'a'",
    ]
    for text in texts {
      let expected = DbmlOutline(text.replacing("↵", with: " "))
      XCTAssertEqual(expected.messages, [], text)
      XCTAssertEqual(expected.definitions.count, 1, text)
      for lineBreak in ["\n", "\r\n", "\n\n ", " // x\n", " /* x\n */ "] {
        let outline = DbmlOutline(text.replacing("↵", with: lineBreak))
        XCTAssertEqual(outline.messages, [], text)
        XCTAssertEqual(outline.definitions, expected.definitions, text)
        XCTAssertEqual(outline.tree, expected.tree, text)
      }
    }
  }

  /// A comment of several lines ends a line, one in a line does not.
  func test_AC_CMT_007_commentsInAnIndex() {
    check([("Table t { a int\n indexes { a /* x\n */ b\n a /* x */ b } }", [], ["Table t {a int; index (a); index (b); index (a, b)}"])])
  }

  func test_AC_API_014_tree() {
    let outline = DbmlOutline("""
      Project p { a: 'b' }
      TablePartial q { a int }
      Table t {
        id int
        x
        indexes { id
          (id, b) }
        `id > 0`
        checks { `id > 1` }
        ~q
        Records { 1 }
      }
      Enum e { a
        b }
      Ref: t.id > u.id
      Ref r { t.id > u.id
        t.id > v.id }
      TableGroup g { t }
      Records u { 1 }
      Note: 'n'
      """)
    XCTAssertEqual(outline.tree, "document(project, tablePartial(column), "
      + "table(column, error, indexes(index, index), checkConstraint, checkConstraint, partialInjection, record), "
      + "enumDefinition(enumValue, enumValue), ref, ref, ref, tableGroup, record, note)")
  }
}
