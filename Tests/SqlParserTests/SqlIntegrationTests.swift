import XCTest
import ParserCore
@testable import SqlParser

final class SqlIntegrationTests: XCTestCase {

    // MARK: - Helper

    private func parse(_ source: String) -> SqlParseResult {
        SqlParser().parse(source)
    }

    // MARK: - Parse Result Structure

    func testParseResultHasTokens() {
        let result = parse("SELECT 1")
        XCTAssertTrue(result.tokens.count > 0)
    }

    func testParseResultHasAST() {
        let result = parse("SELECT 1")
        XCTAssertNotNil(result.ast)
    }

    func testParseResultHasValue() {
        let result = parse("SELECT 1")
        XCTAssertNotNil(result.value)
    }

    func testParseResultRootRange() {
        let result = parse("SELECT 1")
        XCTAssertNotNil(result.ast?.range)
    }

    func testNoErrorsOnValidSQL() {
        let result = parse("SELECT * FROM users WHERE id = 1")
        XCTAssertFalse(result.hasErrors)
    }

    func testHasErrorsOnInvalidSQL() {
        let result = parse("INVALID")
        XCTAssertTrue(result.hasErrors)
    }

    func testEmptyInputNoDiagnostics() {
        let result = parse("")
        XCTAssertTrue(result.diagnostics.isEmpty)
    }

    func testDiagnosticsContainCode() {
        let result = parse("INVALID SQL")
        XCTAssertTrue(result.hasErrors)
        let errors = result.diagnostics.errors
        XCTAssertTrue(errors.count > 0)
        XCTAssertNotNil(errors.first?.code)
    }

    // MARK: - Token Integration

    func testTokenizeMatchesParse() {
        let parser = SqlParser()
        let source = "SELECT * FROM users"
        let tokens = parser.tokenize(source)
        let result = parser.parse(source)
        XCTAssertEqual(tokens.count, result.tokens.count)
    }

    // MARK: - File-Based Parsing

    func testParseFileNotFound() {
        let parser = SqlParser()
        let url = URL(fileURLWithPath: "/nonexistent/file.sql")
        XCTAssertThrowsError(try parser.parseFile(at: url))
    }

    // MARK: - Round-Trip Reconstruction

    func testRoundTripSimpleSelect() {
        let source = "SELECT * FROM users"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripComplexQuery() {
        let source = "SELECT u.id, u.name FROM users u WHERE u.active = TRUE ORDER BY u.name ASC"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripInsert() {
        let source = "INSERT INTO users (name) VALUES ('Alice')"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripUpdate() {
        let source = "UPDATE users SET name = 'Bob' WHERE id = 1"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripDelete() {
        let source = "DELETE FROM users WHERE id = 1"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripCreateTable() {
        let source = "CREATE TABLE users (id INT PRIMARY KEY, name VARCHAR(255))"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripDropTable() {
        let source = "DROP TABLE IF EXISTS users"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    func testRoundTripMultiStatement() {
        let source = "SELECT 1; SELECT 2"
        let result = parse(source)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source)
    }

    // MARK: - Complex Scenarios

    func testComplexJoinQuery() {
        let source = """
        SELECT u.name, o.total, p.name AS product
        FROM users u
        INNER JOIN orders o ON u.id = o.user_id
        LEFT JOIN order_items oi ON o.id = oi.order_id
        LEFT JOIN products p ON oi.product_id = p.id
        WHERE u.active = TRUE
        ORDER BY o.total DESC
        LIMIT 100
        """
        let result = parse(source)
        XCTAssertFalse(result.hasErrors, "Complex query should parse without errors: \(result.diagnostics.all)")
        if case .select(let node) = result.statements.first {
            XCTAssertEqual(node.columns.count, 3)
            XCTAssertEqual(node.joins.count, 3)
            XCTAssertNotNil(node.whereClause)
            XCTAssertNotNil(node.orderBy)
            XCTAssertNotNil(node.limit)
        } else {
            XCTFail("Expected SELECT")
        }
    }

    func testComplexCreateTable() {
        let source = """
        CREATE TABLE orders (
            id INT PRIMARY KEY,
            user_id INT NOT NULL REFERENCES users(id),
            total DECIMAL(10, 2) DEFAULT 0,
            status VARCHAR(20) CHECK (status IN ('pending', 'completed', 'cancelled')),
            created_at TIMESTAMP NOT NULL,
            UNIQUE (user_id, created_at),
            FOREIGN KEY (user_id) REFERENCES users(id)
        )
        """
        let result = parse(source)
        XCTAssertFalse(result.hasErrors, "Complex CREATE TABLE should parse: \(result.diagnostics.all)")
        if case .createTable(let node) = result.statements.first {
            XCTAssertEqual(node.name, "orders")
            XCTAssertEqual(node.columns.count, 5)
            XCTAssertTrue(node.constraints.count >= 2)
        } else {
            XCTFail("Expected CREATE TABLE")
        }
    }

    func testCTEWithComplexQuery() {
        let source = """
        WITH regional_sales AS (
            SELECT region, SUM(amount) AS total_sales
            FROM orders
            GROUP BY region
        )
        SELECT region, total_sales
        FROM regional_sales
        WHERE total_sales > 1000
        ORDER BY total_sales DESC
        """
        let result = parse(source)
        XCTAssertFalse(result.hasErrors, "CTE query should parse: \(result.diagnostics.all)")
        if case .select(let node) = result.statements.first {
            XCTAssertNotNil(node.withClause)
            XCTAssertEqual(node.withClause?.ctes.count, 1)
        } else {
            XCTFail("Expected SELECT")
        }
    }

    // MARK: - Error Recovery Integration

    func testErrorRecoveryPreservesValidStatements() {
        let source = "SELECT 1; INVALID STUFF HERE; SELECT 2; DELETE FROM t"
        let result = parse(source)
        let stmts = result.statements
        XCTAssertTrue(stmts.count >= 3, "Should have at least 3 statements (2 valid + 1 error)")

        let selectCount = stmts.filter {
            if case .select = $0 { return true }
            return false
        }.count
        XCTAssertEqual(selectCount, 2)

        let deleteCount = stmts.filter {
            if case .delete = $0 { return true }
            return false
        }.count
        XCTAssertEqual(deleteCount, 1)
    }

    func testMixedStatementsParsing() {
        let source = """
        CREATE TABLE t (id INT);
        INSERT INTO t (id) VALUES (1);
        UPDATE t SET id = 2 WHERE id = 1;
        SELECT * FROM t;
        DELETE FROM t WHERE id = 2;
        DROP TABLE t
        """
        let result = parse(source)
        let stmts = result.statements
        XCTAssertFalse(result.hasErrors, "Mixed valid statements should not have errors: \(result.diagnostics.all)")
        XCTAssertEqual(stmts.count, 6)
    }

    // MARK: - Expression Edge Cases

    func testNestedFunctionCalls() {
        let source = "SELECT UPPER(TRIM(name)) FROM users"
        let result = parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    func testComplexWhere() {
        let source = "SELECT * FROM users WHERE (age >= 18 AND age <= 65) OR status = 'admin'"
        let result = parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    func testExistsWithCorrelatedSubquery() {
        let source = "SELECT * FROM users u WHERE EXISTS (SELECT 1 FROM orders o WHERE o.user_id = u.id)"
        let result = parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    func testBetweenWithExpressions() {
        let source = "SELECT * FROM events WHERE created_at BETWEEN '2024-01-01' AND '2024-12-31'"
        let result = parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    func testCaseWithMultipleWhens() {
        let source = """
        SELECT CASE
            WHEN score >= 90 THEN 'A'
            WHEN score >= 80 THEN 'B'
            WHEN score >= 70 THEN 'C'
            ELSE 'F'
        END AS grade FROM students
        """
        let result = parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    func testNestedSubqueries() {
        let source = "SELECT * FROM (SELECT * FROM (SELECT 1 AS x) AS inner_sub) AS outer_sub"
        let result = parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - AST Root Node

    func testASTRootNodeStatementsMatchValue() {
        let result = parse("SELECT 1; SELECT 2")
        XCTAssertEqual(result.ast?.statements.count, result.statements.count)
    }

    func testASTRootNodeRange() {
        let source = "SELECT 1"
        let result = parse(source)
        XCTAssertEqual(result.ast?.range.start.offset, 0)
    }

    // MARK: - Dialect Awareness

    func testMySQLDialectParsesLimitOffset() {
        let parser = SqlParser(dialect: .mysql)
        let result = parser.parse("SELECT * FROM users LIMIT 10 OFFSET 5")
        XCTAssertFalse(result.hasErrors)
    }

    func testPostgresDialectParsesBasicSQL() {
        let parser = SqlParser(dialect: .postgresql)
        let result = parser.parse("SELECT * FROM users WHERE id = 1")
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - Source Range Accuracy

    func testTokenRangesAreAccurate() {
        let source = "SELECT id FROM users"
        let result = parse(source)
        for token in result.tokens where !token.isEOF {
            let extracted = token.range.substring(from: source)
            XCTAssertEqual(extracted, token.text, "Token range should extract correct text")
        }
    }

    func testStatementRangeCoversFullStatement() {
        let source = "SELECT * FROM users WHERE id = 1"
        let result = parse(source)
        if case .select(let node) = result.statements.first {
            XCTAssertEqual(node.range.start.offset, 0)
            XCTAssertTrue(node.range.end.offset > 0)
        }
    }
}
