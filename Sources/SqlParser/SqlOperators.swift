import ParserCore

/// How tightly an operator binds, from the loosest to the tightest. Each dialect has an order of its own, so the same sign
/// is not at the same level in all of them.
enum SqlOperatorLevel: Int {
  /// `:=` and `+=`. The only ones that go from right to left.
  case assignment
  case or, xor, and, not
  /// `IS`. In SQLite also `=`, and `LIKE` with its like.
  case equality
  case comparison
  /// `IN`, `BETWEEN`, `LIKE` and other tests.
  case test
  /// Bits have three levels in MySQL. Elsewhere they are all at the last one, with what else PostgreSQL has.
  case bitOr, bitAnd, shift
  case addition, multiplication, power
  /// What SQLite and MySQL read before they multiply.
  case tight
  case zone, collation
  case sign
  /// What belongs to the operand: `a::int`, `a[1]`, `(a).b`.
  case part

  var next: Self { Self(rawValue: rawValue + 1) ?? self }
}

/// An operator behind an operand.
struct SqlInfixOperator {
  let name: String
  let level: SqlOperatorLevel
  /// How many tokens it has: three in `AT TIME ZONE`.
  var length = 1

  var isNegated: Bool { name.hasPrefix("NOT ") }
  /// The name without a `NOT` before it.
  var positiveName: String { isNegated ? String(name.dropFirst(4)) : name }
}

extension SqlParserState {
  /// The sign before an operand that stands here, and the level of the operand. Nil if there is none.
  var prefixOperator: (name: String, level: SqlOperatorLevel)? {
    switch currentKind {
    case .minus: return ("-", dialect == .sqlServer ? .multiplication : .sign)
    case .plus: return ("+", dialect == .sqlServer ? .multiplication : .sign)
    case .tilde: return ("~", dialect == .postgresql ? .addition : .sign)
    case .otherOperator("!"): return ("!", .sign) // MySQL
    case .otherOperator(let sign) where dialect == .postgresql && sign != ":" && sign != ":=": return (sign, .addition)
    default: return nil
    }
  }

  /// The operator behind the operand that ends here. Nil if there is none.
  var infixOperator: SqlInfixOperator? {
    let isMySQL = dialect == .mysql, isPostgres = dialect == .postgresql, isSQLite = dialect == .sqlite
    let isAddition = dialect == .sqlServer // It has only one level for `+` and all bits.
    func at(_ level: SqlOperatorLevel, _ name: String) -> SqlInfixOperator { SqlInfixOperator(name: name, level: level) }

    switch currentKind {
    case .keyword, .identifier:
      guard let (level, length) = wordOperator() else { return nil }
      let name = length == 1 || kind(at: 1) == .leftParen ? word : (0..<length).map(word(at:)).joined(separator: " ")
      return SqlInfixOperator(name: name, level: isSQLite && level == .test ? .equality : level, length: length)
    case .equals: return at(isSQLite ? .equality : .comparison, "=")
    case .notEquals: return at(isSQLite ? .equality : .comparison, "!=")
    case .lessThan: return at(.comparison, "<")
    case .greaterThan: return at(.comparison, ">")
    case .lessOrEqual: return at(.comparison, "<=")
    case .greaterOrEqual: return at(.comparison, ">=")
    case .nullSafeEquals: return at(.comparison, "<=>")
    case .plus: return at(.addition, "+")
    case .minus: return at(.addition, "-")
    case .asterisk: return at(.multiplication, "*")
    case .slash: return at(.multiplication, "/")
    case .percent: return at(.multiplication, "%")
    case .doublePipe: return isMySQL ? at(.or, "OR") : at(isSQLite ? .tight : isPostgres ? .shift : .addition, "||")
    case .bitwiseAnd: return at(isAddition ? .addition : isMySQL ? .bitAnd : .shift, "&")
    case .bitwiseOr: return at(isAddition ? .addition : isMySQL ? .bitOr : .shift, "|")
    case .bitwiseXor: return at(isAddition ? .addition : isMySQL || isPostgres ? .power : .shift, "^")
    case .arrow, .doubleArrow: return at(isPostgres ? .shift : .tight, currentToken.text)
    case .tilde, .tildeAsterisk, .exclamationTilde, .exclamationTildeAsterisk, .atGreaterThan, .lessThanAt, .questionPipe, .questionAmpersand:
      return at(.shift, currentToken.text)
    case .questionMark: return isPostgres && isOperand(at: 1) ? at(.shift, "?") : nil
    case .otherOperator(let sign):
      switch sign {
      case ":": return nil
      case ":=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=": return at(.assignment, sign)
      case "!<", "!>": return at(.comparison, sign)
      case "<<", ">>": return at(isAddition ? .addition : .shift, sign)
      case "&&" where !isPostgres: return at(.and, "AND")
      default: return isPostgres ? at(.shift, sign) : nil
      }
    case .doubleColon, .leftBracket: return at(.part, currentToken.text)
    case .dot:
      switch previousKind {
      case .stringLiteral, .integerLiteral, .decimalLiteral, .hexLiteral, .bitLiteral: return nil
      default: return at(.part, ".")
      }
    default: return nil
    }
  }

  /// The level of the operand behind the operator that stands here.
  func operandLevel(behind next: SqlInfixOperator) -> SqlOperatorLevel {
    // What stands behind `a IS TRUE` belongs to the whole test, as it does behind `a IS NULL`. In SQLite, `TRUE` is an operand.
    let isTruthValue = ["TRUE", "FALSE", "UNKNOWN"].contains(word(at: next.length)) && dialect != .sqlite
    if isTruthValue && (next.name == "IS" || next.name == "IS NOT") { return .part }
    return next.level == .assignment ? next.level : next.level.next
  }

  /// The level of the operator that begins with this word, and how many words it has. Most of these words are also names, so
  /// they are an operator only if the right thing follows.
  private func wordOperator(at offset: Int = 0) -> (SqlOperatorLevel, length: Int)? {
    let next = word(at: offset + 1)
    switch word(at: offset) {
    case "OR": return (.or, 1)
    case "XOR": return isOperand(at: offset + 1) ? (.xor, 1) : nil
    case "AND": return (.and, 1)
    case "IS":
      let end = next == "NOT" ? 2 : 1
      if isWord("NULL", at: end) { return (.equality, end + 1) }
      return (.equality, isWord("DISTINCT", at: end) && isWord("FROM", at: end + 1) ? end + 2 : end)
    case "ISNULL", "NOTNULL": return [.ansi, .postgresql, .sqlite].contains(dialect) ? (.equality, 1) : nil
    case "NOT":
      if next == "NULL" { return (.equality, 2) }
      guard offset == 0, let (level, length) = wordOperator(at: 1), level == .test else { return nil }
      return (.test, length + 1)
    case "IN", "BETWEEN", "LIKE": return (.test, 1)
    case "ILIKE", "GLOB", "MATCH", "REGEXP", "RLIKE": return isOperand(at: offset + 1) ? (.test, 1) : nil
    case "SIMILAR": return next == "TO" ? (.test, 2) : nil
    case "SOUNDS": return next == "LIKE" ? (.test, 2) : nil
    case "MEMBER": return next == "OF" ? (.test, 2) : nil
    case "OVERLAPS": return isOperand(at: offset + 1) ? (.shift, 1) : nil
    case "DIV", "MOD": return [.ansi, .mysql].contains(dialect) && isOperand(at: offset + 1) ? (.multiplication, 1) : nil
    case "COLLATE": return (.collation, 1)
    case "AT": return next == "TIME" && isWord("ZONE", at: offset + 2) ? (.zone, 3) : nil
    case "AGAINST": return kind(at: offset + 1) == .leftParen ? (.part, 1) : nil
    case "OPERATOR": // `OPERATOR(public.=)`
      let group = groupLength(at: offset + 1)
      return group > 2 ? (.shift, group + 1) : nil
    default: return nil
    }
  }
}
