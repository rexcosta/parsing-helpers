public enum SqlTokenKind: Sendable, Equatable, Codable {
  // Keywords (case-insensitive matching, normalized to uppercase)
  case keyword(String)

  // Identifiers
  case identifier(String)        // Unquoted: users
  case quotedIdentifier(String)  // "column", `column`, [column] — value is unquoted content

  // Literals
  case stringLiteral(String)     // 'hello' — value is unquoted content
  case integerLiteral(String)    // 42 — preserves original text
  case decimalLiteral(String)    // 3.14
  case hexLiteral(String)        // 0xFF or X'FF'
  case bitLiteral(String)        // B'101' — value is the bits

  // Operators
  case plus                      // +
  case minus                     // -
  case asterisk                  // *
  case slash                     // /
  case percent                   // %
  case equals                    // =
  case notEquals                 // != or <>
  case lessThan                  // <
  case greaterThan               // >
  case lessOrEqual               // <=
  case greaterOrEqual            // >=
  case doublePipe                // ||
  case doubleColon               // :: (PG cast)
  case arrow                     // ->
  case doubleArrow               // ->>

  // Bitwise operators
  case bitwiseAnd                // &
  case bitwiseOr                 // |
  case bitwiseXor                // ^
  case tilde                     // ~

  // MySQL
  case nullSafeEquals            // <=>

  // PostgreSQL
  case tildeAsterisk             // ~*
  case exclamationTilde          // !~
  case exclamationTildeAsterisk  // !~*
  case atGreaterThan             // @>
  case lessThanAt                // <@
  case questionPipe              // ?|
  case questionAmpersand         // ?&

  /// All others, with their text: `<<`, `>>`, `&&` and `:=` in any dialect, and what PostgreSQL makes of
  /// signs that stand together, such as `#>>` or `<->`.
  case otherOperator(String)

  // Punctuation
  case leftParen                 // (
  case rightParen                // )
  case leftBracket               // [ where it does not begin a name: PG arrays
  case rightBracket              // ]
  case comma                     // ,
  case semicolon                 // ; or what stands behind DELIMITER (MySQL)
  case dot                       // .
  case doubleArrowRight          // => (named parameter)

  // Placeholders
  case questionMark              // ?
  case numberedParam(String)     // $1
  case namedParam(String)        // :name or @name

  // Special
  case batchSeparator            // GO (SQL Server) or / (Oracle) in a line of its own

  // Error
  case unknown(String)           // Unrecognized

  // End
  case eof
}
