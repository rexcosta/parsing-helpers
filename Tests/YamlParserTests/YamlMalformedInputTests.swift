import Testing
import ParserCore
import YamlParser

@Suite("Malformed and deeply nested input")
struct YamlMalformedInputTests {
  private func value(_ source: String) -> YamlValue? { YamlParser().parse(source).value?.first?.value }
  private func errors(_ source: String) -> [String?] { YamlParser().parse(source).diagnostics.errors.map(\.code) }
  private func nested(_ open: String, _ close: String, _ n: Int, _ inner: String = "") -> String {
    String(repeating: open, count: n) + inner + String(repeating: close, count: n)
  }

  @Test("PR-03: a token that cannot start a value is reported once and skipped", arguments: ["[}", "[:", "[}]", "[ : ]"])
  func unexpectedToken(source: String) {
    #expect(errors(source) == [YamlDiagnosticCode.unexpectedToken.rawValue])
  }

  @Test("PR-03: the items around it are kept")
  func itemsAreKept() {
    #expect(value("[a, : , b]") == .sequence([.scalar("a", .plain), .scalar("b", .plain)]))
  }

  @Test("PR-02: past 64 levels there is one error, and parsing goes on after the over-deep value", arguments: [65, 1_000])
  func pastTheLimit(depth: Int) {
    #expect(errors(nested("[", "]", 64)).isEmpty)
    #expect(errors(nested("[", "]", depth)) == [YamlDiagnosticCode.depthLimitExceeded.rawValue])
    #expect(errors(nested("{a: ", "}", depth, "1")) == [YamlDiagnosticCode.depthLimitExceeded.rawValue])
    guard case .sequence(let items)? = value("[" + nested("[", "]", depth) + ", b]") else { Issue.record("no sequence"); return }
    #expect(items.last == .scalar("b", .plain))
  }

  @Test("P-40: any number of anchors may stand before one value")
  func manyAnchors() {
    let source = String(repeating: "&a ", count: 20_000) + "&b x"
    #expect(errors(source).isEmpty)
    #expect(value(source) == .scalar("x", .plain))
    #expect(value("- &a &b x\n- *a\n- *b") == .sequence([
      .scalar("x", .plain), .alias(name: "a", resolved: .scalar("x", .plain)), .alias(name: "b", resolved: .scalar("x", .plain)),
    ]))
  }

  @Test("PR-04: an alias may not make the document more than 512 levels deep")
  func aliasChain() {
    func chain(_ count: Int) -> String { "- &a0 [1]\n" + (1...count).map { "- &a\($0) [*a\($0 - 1)]\n" }.joined() }
    #expect(errors(chain(255)).isEmpty)
    #expect(errors(chain(256)) == [YamlDiagnosticCode.depthLimitExceeded.rawValue])
    guard case .sequence(let items)? = value(chain(5_000)) else { Issue.record("no sequence"); return }
    #expect(items.count == 5_001)
    #expect(items[256] == .sequence([.null]))
  }

  @Test("Every input of up to three YAML characters returns")
  func everyShortInput() {
    let alphabet = "[]{},:-?#&*!|>'\"%a \n".map(String.init)
    var inputs = [""]
    for _ in 1...3 {
      inputs = inputs.flatMap { head in alphabet.map { head + $0 } }
      for input in inputs { _ = YamlParser().parse(input) }
    }
  }
}
