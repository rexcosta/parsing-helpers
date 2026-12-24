import Testing
@testable import YamlParser
import ParserCore

@Suite("YamlParser")
struct YamlParserTests {

  private func parse(_ source: String) -> YamlParseResult {
    YamlParser().parse(source)
  }

  private func parseFirst(_ source: String) -> YamlValue? {
    parse(source).value?.first?.value
  }

  // MARK: - Empty Input

  @Test("Empty input returns empty documents with info diagnostic")
  func emptyInput() {
    let result = parse("")
    #expect(result.value == nil || result.value?.isEmpty == true)
    let infoDiags = result.diagnostics.all.filter { $0.severity == .info }
    #expect(infoDiags.contains { $0.code == YamlDiagnosticCode.emptyInput.rawValue })
  }

  @Test("Whitespace-only input returns empty documents with info diagnostic")
  func whitespaceOnlyInput() {
    let result = parse("   \n  \n")
    let infoDiags = result.diagnostics.all.filter { $0.severity == .info }
    #expect(infoDiags.contains { $0.code == YamlDiagnosticCode.emptyInput.rawValue })
  }

  // MARK: - Single Scalar

  @Test("Single plain scalar")
  func singleScalar() {
    let value = parseFirst("hello")
    #expect(value == .scalar("hello", .plain))
  }

  // MARK: - Simple Mapping

  @Test("Simple key-value mapping")
  func simpleMapping() {
    let value = parseFirst("key: value")
    #expect(value == .mapping([("key", .scalar("value", .plain))]))
  }

  // MARK: - Nested Mapping

  @Test("Nested mapping")
  func nestedMapping() {
    let source = """
    outer:
      inner: value
    """
    let value = parseFirst(source)
    let expected: YamlValue = .mapping([
      ("outer", .mapping([("inner", .scalar("value", .plain))]))
    ])
    #expect(value == expected)
  }

  // MARK: - Block Sequence

  @Test("Block sequence")
  func blockSequence() {
    let source = "- a\n- b\n- c"
    let value = parseFirst(source)
    let expected: YamlValue = .sequence([
      .scalar("a", .plain),
      .scalar("b", .plain),
      .scalar("c", .plain),
    ])
    #expect(value == expected)
  }

  // MARK: - Mixed Mapping + Sequence

  @Test("Mapping with sequence value")
  func mappingWithSequence() {
    let source = """
    items:
      - one
      - two
    """
    let value = parseFirst(source)
    let expected: YamlValue = .mapping([
      ("items", .sequence([
        .scalar("one", .plain),
        .scalar("two", .plain),
      ]))
    ])
    #expect(value == expected)
  }

  // MARK: - Flow Collections

  @Test("Flow mapping")
  func flowMapping() {
    let value = parseFirst("{a: 1, b: 2}")
    let expected: YamlValue = .mapping([
      ("a", .scalar("1", .plain)),
      ("b", .scalar("2", .plain)),
    ])
    #expect(value == expected)
  }

  @Test("Flow sequence")
  func flowSequence() {
    let value = parseFirst("[1, 2, 3]")
    let expected: YamlValue = .sequence([
      .scalar("1", .plain),
      .scalar("2", .plain),
      .scalar("3", .plain),
    ])
    #expect(value == expected)
  }

  // MARK: - Quoted Strings

  @Test("Single-quoted string value")
  func singleQuotedString() {
    let value = parseFirst("key: 'hello'")
    #expect(value == .mapping([("key", .scalar("hello", .singleQuoted))]))
  }

  @Test("Double-quoted string with newline escape")
  func doubleQuotedStringEscape() {
    let value = parseFirst("key: \"hello\\nworld\"")
    #expect(value == .mapping([("key", .scalar("hello\nworld", .doubleQuoted))]))
  }

  // MARK: - Null Values

  @Test("Tilde resolves to null")
  func tildeNull() {
    let value = parseFirst("key: ~")
    #expect(value == .mapping([("key", .null)]))
  }

  @Test("Literal null resolves to null")
  func literalNull() {
    let value = parseFirst("key: null")
    #expect(value == .mapping([("key", .null)]))
  }

  @Test("Empty mapping value resolves to null")
  func emptyMappingValue() {
    // "key:" with nothing after should produce a null value
    let value = parseFirst("key:")
    #expect(value == .mapping([("key", .null)]))
  }

  // MARK: - Block Scalars

  @Test("Literal block scalar preserves newlines")
  func literalBlockScalar() {
    let source = "text: |\n  line1\n  line2\n"
    let value = parseFirst(source)
    if case .mapping(let pairs) = value {
      #expect(pairs.count == 1)
      #expect(pairs.first?.key == "text")
      if case .scalar(let text, let style) = pairs.first?.value {
        #expect(style == .literal)
        #expect(text.contains("line1"))
        #expect(text.contains("line2"))
      } else {
        Issue.record("Expected scalar value for block literal")
      }
    } else {
      Issue.record("Expected mapping, got \(String(describing: value))")
    }
  }

  @Test("Folded block scalar")
  func foldedBlockScalar() {
    let source = "text: >\n  line1\n  line2\n"
    let value = parseFirst(source)
    if case .mapping(let pairs) = value {
      #expect(pairs.count == 1)
      if case .scalar(_, let style) = pairs.first?.value {
        #expect(style == .folded)
      } else {
        Issue.record("Expected scalar value for block folded")
      }
    } else {
      Issue.record("Expected mapping, got \(String(describing: value))")
    }
  }

  // MARK: - Multi-document

  @Test("Multiple documents separated by ---")
  func multiDocument() {
    let source = "---\nfirst\n---\nsecond\n"
    let result = parse(source)
    #expect((result.value?.count ?? 0) >= 2)
    if let docs = result.value, docs.count >= 2 {
      #expect(docs[0].value == .scalar("first", .plain))
      #expect(docs[1].value == .scalar("second", .plain))
    }
  }

  // MARK: - Anchors and Aliases

  @Test("Anchor and alias resolve to same value")
  func anchorAndAlias() {
    let source = "a: &ref hello\nb: *ref\n"
    let value = parseFirst(source)
    if case .mapping(let pairs) = value {
      #expect(pairs.count == 2)
      #expect(pairs[0].value == .scalar("hello", .plain))
      if case .alias(let name, let resolved) = pairs[1].value {
        #expect(name == "ref")
        #expect(resolved == .scalar("hello", .plain))
      } else {
        Issue.record("Expected alias, got \(pairs[1].value)")
      }
    } else {
      Issue.record("Expected mapping, got \(String(describing: value))")
    }
  }

  @Test("Undefined alias produces error diagnostic")
  func undefinedAlias() {
    let source = "key: *missing\n"
    let result = parse(source)
    #expect(result.diagnostics.hasErrors)
    let errors = result.diagnostics.errors
    #expect(errors.contains { $0.code == YamlDiagnosticCode.undefinedAlias.rawValue })
  }

  // MARK: - Real-world YAML

  @Test("Docker Compose style YAML")
  func dockerCompose() {
    let source = """
    version: '3'
    services:
      web:
        image: nginx
        ports:
          - '80:80'
    """
    let result = parse(source)
    #expect(!result.diagnostics.hasErrors)
    let value = result.value?.first?.value
    if case .mapping(let pairs) = value {
      #expect(pairs.contains { $0.key == "version" })
      #expect(pairs.contains { $0.key == "services" })
    } else {
      Issue.record("Expected mapping for docker-compose YAML")
    }
  }

  @Test("GitHub Actions style YAML")
  func githubActions() {
    let source = """
    name: CI
    on:
      push:
        branches:
          - main
    jobs:
      build:
        runs-on: ubuntu-latest
        steps:
          - uses: actions/checkout@v4
          - name: Build
            run: make build
    """
    let result = parse(source)
    #expect(!result.diagnostics.hasErrors)
    let value = result.value?.first?.value
    if case .mapping(let pairs) = value {
      #expect(pairs.contains { $0.key == "name" })
      #expect(pairs.contains { $0.key == "on" })
      #expect(pairs.contains { $0.key == "jobs" })
    } else {
      Issue.record("Expected mapping for GitHub Actions YAML")
    }
  }

  // MARK: - Naming

  @Test("YamlDocument names its source location range")
  func yamlDocument_usesRange() {
    #expect(YamlDocument(value: .null, range: .empty).range == .empty)
  }
}
