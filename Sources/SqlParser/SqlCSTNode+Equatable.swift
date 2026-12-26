import ParserCore

// `==` of the three types through which a statement can contain itself. They ask `DeepComparison` before they go a level
// deeper. All other types have the `==` that the compiler makes, and that one sees each property.
//
// Here, too, the compiler says what is missing: a case without a line, and a value that a line does not name. (For a value
// that a line names and does not compare, it is a warning.) A new case belongs in `isDeeplyEqual`, unless it holds only
// names, texts, numbers and ranges.

extension Box {
  public static func == (lhs: Self, rhs: Self) -> Bool {
    guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
    return lhs.value == rhs.value
  }
}

extension TableRef {
  public static func == (lhs: Self, rhs: Self) -> Bool {
    switch (lhs, rhs) {
    case let (.named(l0, l1, l2), .named(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    default: return isDeeplyEqual(lhs, rhs)
    }
  }

  /// `==` for all that can have a level below it.
  private static func isDeeplyEqual(_ lhs: Self, _ rhs: Self) -> Bool {
    guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
    switch (lhs, rhs) {
    case let (.subquery(l0, l1, l2), .subquery(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.subquery, _): return false
    case let (.function(l0, l1, l2), .function(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.function, _): return false
    case let (.lateral(l0, l1), .lateral(r0, r1)): return l0 == r0 && l1 == r1
    case (.lateral, _): return false
    case let (.joined(l0, l1, l2, l3), .joined(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.joined, _): return false
    case let (.renamed(l0, l1, l2), .renamed(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.renamed, _): return false
    case (.named, _): return false
    }
  }
}

extension SqlExpression {
  public static func == (lhs: Self, rhs: Self) -> Bool {
    switch (lhs, rhs) {
    case let (.identifier(l0, l1), .identifier(r0, r1)): return l0 == r0 && l1 == r1
    case let (.qualifiedIdentifier(l0, l1, l2), .qualifiedIdentifier(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case let (.stringLiteral(l0, l1), .stringLiteral(r0, r1)): return l0 == r0 && l1 == r1
    case let (.integerLiteral(l0, l1), .integerLiteral(r0, r1)): return l0 == r0 && l1 == r1
    case let (.decimalLiteral(l0, l1), .decimalLiteral(r0, r1)): return l0 == r0 && l1 == r1
    case let (.boolLiteral(l0, l1), .boolLiteral(r0, r1)): return l0 == r0 && l1 == r1
    case let (.nullLiteral(l0), .nullLiteral(r0)): return l0 == r0
    case let (.star(l0), .star(r0)): return l0 == r0
    case let (.qualifiedStar(l0, l1), .qualifiedStar(r0, r1)): return l0 == r0 && l1 == r1
    case let (.placeholder(l0, l1), .placeholder(r0, r1)): return l0 == r0 && l1 == r1
    case let (.hexLiteral(l0, l1), .hexLiteral(r0, r1)): return l0 == r0 && l1 == r1
    case let (.bitLiteral(l0, l1), .bitLiteral(r0, r1)): return l0 == r0 && l1 == r1
    default: return isDeeplyEqual(lhs, rhs)
    }
  }

  /// `==` for all that can have a level below it.
  private static func isDeeplyEqual(_ lhs: Self, _ rhs: Self) -> Bool {
    guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
    switch (lhs, rhs) {
    case let (.binary(l0, l1, l2, l3), .binary(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.binary, _): return false
    case let (.unary(l0, l1, l2), .unary(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.unary, _): return false
    case let (.parenthesized(l0, l1), .parenthesized(r0, r1)): return l0 == r0 && l1 == r1
    case (.parenthesized, _): return false
    case let (.functionCall(l0, l1, l2, l3), .functionCall(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.functionCall, _): return false
    case let (.aggregate(l0, l1, l2, l3), .aggregate(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.aggregate, _): return false
    case let (.caseExpr(l0, l1, l2, l3), .caseExpr(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.caseExpr, _): return false
    case let (.cast(l0, l1, l2), .cast(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.cast, _): return false
    case let (.inList(l0, l1, l2, l3), .inList(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.inList, _): return false
    case let (.inSubquery(l0, l1, l2, l3), .inSubquery(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.inSubquery, _): return false
    case let (.between(l0, l1, l2, l3, l4), .between(r0, r1, r2, r3, r4)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3 && l4 == r4
    case (.between, _): return false
    case let (.like(l0, l1, l2, l3, l4), .like(r0, r1, r2, r3, r4)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3 && l4 == r4
    case (.like, _): return false
    case let (.isNull(l0, l1, l2), .isNull(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.isNull, _): return false
    case let (.exists(l0, l1), .exists(r0, r1)): return l0 == r0 && l1 == r1
    case (.exists, _): return false
    case let (.subquery(l0, l1), .subquery(r0, r1)): return l0 == r0 && l1 == r1
    case (.subquery, _): return false
    case let (.interval(l0, l1, l2), .interval(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.interval, _): return false
    case let (.row(l0, l1), .row(r0, r1)): return l0 == r0 && l1 == r1
    case (.row, _): return false
    case let (.array(l0, l1), .array(r0, r1)): return l0 == r0 && l1 == r1
    case (.array, _): return false
    case let (.element(l0, l1, l2), .element(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.element, _): return false
    case let (.slice(l0, l1, l2, l3), .slice(r0, r1, r2, r3)): return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3
    case (.slice, _): return false
    case let (.pattern(l0, l1, l2, l3, l4, l5), .pattern(r0, r1, r2, r3, r4, r5)):
      return l0 == r0 && l1 == r1 && l2 == r2 && l3 == r3 && l4 == r4 && l5 == r5
    case (.pattern, _): return false
    case let (.call(l0, l1, l2), .call(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.call, _): return false
    case let (.aliased(l0, l1, l2), .aliased(r0, r1, r2)): return l0 == r0 && l1 == r1 && l2 == r2
    case (.aliased, _): return false
    case (.identifier, _), (.qualifiedIdentifier, _), (.stringLiteral, _), (.integerLiteral, _), (.decimalLiteral, _),
      (.boolLiteral, _), (.nullLiteral, _), (.star, _), (.qualifiedStar, _), (.placeholder, _), (.hexLiteral, _),
      (.bitLiteral, _): return false
    }
  }
}
