import XCTest
import ParserCore
@testable import SqlParser

final class SqlParserTests: XCTestCase {

    // MARK: - Helper

    private func parse(_ source: String, dialect: SqlDialect = .ansi) -> SqlParseResult {
        let parser = SqlParser(dialect: dialect)
        return parser.parse(source)
    }

    private func statements(_ source: String) -> [SqlStatement] {
        parse(source).statements
    }

    private func firstStatement(_ source: String) -> SqlStatement? {
        statements(source).first
    }

    private func selectNode(_ source: String) -> SelectNode? {
        if case .select(let node) = firstStatement(source) {
            return node
        }
        return nil
    }

    // MARK: - Empty / Whitespace

    func testEmptyInput() {
        let result = parse("")
        XCTAssertEqual(result.statements.count, 0)
        XCTAssertFalse(result.hasErrors)
    }

    func testWhitespaceOnly() {
        let result = parse("   \n\t  ")
        XCTAssertEqual(result.statements.count, 0)
        XCTAssertFalse(result.hasErrors)
    }

    func testBareSemicolons() {
        let result = parse(";;")
        XCTAssertEqual(result.statements.count, 2)
        if case .empty = result.statements[0] {} else {
            XCTFail("Expected empty statement")
        }
    }

    // MARK: - SELECT Basics

    func testSelectStar() {
        let node = selectNode("SELECT *")
        XCTAssertNotNil(node)
        XCTAssertEqual(node?.columns.count, 1)
        if case .allColumns = node?.columns[0] {} else {
            XCTFail("Expected allColumns")
        }
    }

    func testSelectStarFromTable() {
        let node = selectNode("SELECT * FROM users")
        XCTAssertNotNil(node)
        XCTAssertEqual(node?.columns.count, 1)
        XCTAssertNotNil(node?.from)
        if case .named(let name, _, _) = node?.from?.table {
            XCTAssertEqual(name, "users")
        } else {
            XCTFail("Expected named table 'users'")
        }
    }

    func testSelectColumns() {
        let node = selectNode("SELECT id, name, email FROM users")
        XCTAssertNotNil(node)
        XCTAssertEqual(node?.columns.count, 3)
    }

    func testSelectColumnAlias() {
        let node = selectNode("SELECT id AS user_id FROM users")
        XCTAssertNotNil(node)
        if case .expr(_, let alias) = node?.columns[0] {
            XCTAssertEqual(alias, "user_id")
        } else {
            XCTFail("Expected expression with alias")
        }
    }

    func testSelectImplicitAlias() {
        let node = selectNode("SELECT id user_id FROM users")
        XCTAssertNotNil(node)
        if case .expr(_, let alias) = node?.columns[0] {
            XCTAssertEqual(alias, "user_id")
        } else {
            XCTFail("Expected expression with implicit alias")
        }
    }

    func testSelectDistinct() {
        let node = selectNode("SELECT DISTINCT name FROM users")
        XCTAssertNotNil(node)
        XCTAssertTrue(node?.isDistinct == true)
    }

    func testSelectQualifiedStar() {
        let node = selectNode("SELECT u.* FROM users u")
        XCTAssertNotNil(node)
        if case .qualifiedAllColumns(let table, _) = node?.columns[0] {
            XCTAssertEqual(table, "u")
        } else {
            XCTFail("Expected qualified all columns")
        }
    }

    func testSelectQualifiedColumn() {
        let node = selectNode("SELECT u.name FROM users u")
        XCTAssertNotNil(node)
        if case .expr(let expr, _) = node?.columns[0] {
            if case .qualifiedIdentifier(let table, let col, _) = expr {
                XCTAssertEqual(table, "u")
                XCTAssertEqual(col, "name")
            } else {
                XCTFail("Expected qualified identifier")
            }
        }
    }

    // MARK: - FROM

    func testFromWithAlias() {
        let node = selectNode("SELECT * FROM users AS u")
        if case .named(let name, let alias, _) = node?.from?.table {
            XCTAssertEqual(name, "users")
            XCTAssertEqual(alias, "u")
        } else {
            XCTFail("Expected named table with alias")
        }
    }

    func testFromWithImplicitAlias() {
        let node = selectNode("SELECT * FROM users u")
        if case .named(let name, let alias, _) = node?.from?.table {
            XCTAssertEqual(name, "users")
            XCTAssertEqual(alias, "u")
        } else {
            XCTFail("Expected named table with implicit alias")
        }
    }

    // MARK: - WHERE

    func testSelectWhere() {
        let node = selectNode("SELECT * FROM users WHERE id = 1")
        XCTAssertNotNil(node?.whereClause)
        if case .binary(_, let op, _, _) = node?.whereClause {
            XCTAssertEqual(op, "=")
        } else {
            XCTFail("Expected binary expression")
        }
    }

    func testSelectWhereAnd() {
        let node = selectNode("SELECT * FROM users WHERE id = 1 AND name = 'Alice'")
        XCTAssertNotNil(node?.whereClause)
        if case .binary(_, let op, _, _) = node?.whereClause {
            XCTAssertEqual(op, "AND")
        } else {
            XCTFail("Expected AND expression")
        }
    }

    func testSelectWhereOr() {
        let node = selectNode("SELECT * FROM users WHERE id = 1 OR id = 2")
        if case .binary(_, let op, _, _) = node?.whereClause {
            XCTAssertEqual(op, "OR")
        } else {
            XCTFail("Expected OR expression")
        }
    }

    // MARK: - JOIN

    func testInnerJoin() {
        let node = selectNode("SELECT * FROM users INNER JOIN orders ON users.id = orders.user_id")
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertEqual(node?.joins[0].joinType, .inner)
        if case .on = node?.joins[0].condition {} else {
            XCTFail("Expected ON condition")
        }
    }

    func testLeftOuterJoin() {
        let node = selectNode("SELECT * FROM users LEFT OUTER JOIN orders ON users.id = orders.user_id")
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertEqual(node?.joins[0].joinType, .left)
    }

    func testLeftJoin() {
        let node = selectNode("SELECT * FROM users LEFT JOIN orders ON users.id = orders.user_id")
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertEqual(node?.joins[0].joinType, .left)
    }

    func testRightJoin() {
        let node = selectNode("SELECT * FROM users RIGHT JOIN orders ON users.id = orders.user_id")
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertEqual(node?.joins[0].joinType, .right)
    }

    func testFullOuterJoin() {
        let node = selectNode("SELECT * FROM users FULL OUTER JOIN orders ON users.id = orders.user_id")
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertEqual(node?.joins[0].joinType, .full)
    }

    func testCrossJoin() {
        let node = selectNode("SELECT * FROM users CROSS JOIN products")
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertEqual(node?.joins[0].joinType, .cross)
        XCTAssertNil(node?.joins[0].condition)
    }

    func testJoinUsing() {
        let node = selectNode("SELECT * FROM users JOIN orders USING (user_id)")
        XCTAssertEqual(node?.joins.count, 1)
        if case .using(let cols) = node?.joins[0].condition {
            XCTAssertEqual(cols, ["user_id"])
        } else {
            XCTFail("Expected USING condition")
        }
    }

    func testMultipleJoins() {
        let node = selectNode("SELECT * FROM a JOIN b ON a.id = b.aid JOIN c ON b.id = c.bid")
        XCTAssertEqual(node?.joins.count, 2)
    }

    // MARK: - GROUP BY / HAVING

    func testGroupBy() {
        let node = selectNode("SELECT department, COUNT(*) FROM users GROUP BY department")
        XCTAssertNotNil(node?.groupBy)
        XCTAssertEqual(node?.groupBy?.count, 1)
    }

    func testGroupByHaving() {
        let node = selectNode("SELECT department, COUNT(*) FROM users GROUP BY department HAVING COUNT(*) > 5")
        XCTAssertNotNil(node?.groupBy)
        XCTAssertNotNil(node?.having)
    }

    // MARK: - ORDER BY

    func testOrderByAsc() {
        let node = selectNode("SELECT * FROM users ORDER BY name ASC")
        XCTAssertEqual(node?.orderBy?.count, 1)
        XCTAssertEqual(node?.orderBy?[0].direction, .asc)
    }

    func testOrderByDesc() {
        let node = selectNode("SELECT * FROM users ORDER BY created_at DESC")
        XCTAssertEqual(node?.orderBy?.count, 1)
        XCTAssertEqual(node?.orderBy?[0].direction, .desc)
    }

    func testOrderByMultiple() {
        let node = selectNode("SELECT * FROM users ORDER BY name ASC, id DESC")
        XCTAssertEqual(node?.orderBy?.count, 2)
        XCTAssertEqual(node?.orderBy?[0].direction, .asc)
        XCTAssertEqual(node?.orderBy?[1].direction, .desc)
    }

    func testOrderByNoDirection() {
        let node = selectNode("SELECT * FROM users ORDER BY name")
        XCTAssertEqual(node?.orderBy?.count, 1)
        XCTAssertNil(node?.orderBy?[0].direction)
    }

    // MARK: - LIMIT / OFFSET

    func testLimit() {
        let node = selectNode("SELECT * FROM users LIMIT 10")
        XCTAssertNotNil(node?.limit)
        if case .integerLiteral(let val, _) = node?.limit {
            XCTAssertEqual(val, "10")
        }
    }

    func testLimitOffset() {
        let node = selectNode("SELECT * FROM users LIMIT 10 OFFSET 20")
        XCTAssertNotNil(node?.limit)
        XCTAssertNotNil(node?.offset)
    }

    // MARK: - UNION / INTERSECT / EXCEPT

    func testUnion() {
        let node = selectNode("SELECT id FROM a UNION SELECT id FROM b")
        XCTAssertNotNil(node?.setOperation)
        XCTAssertEqual(node?.setOperation?.value.kind, .union)
        XCTAssertFalse(node?.setOperation?.value.all ?? true)
    }

    func testUnionAll() {
        let node = selectNode("SELECT id FROM a UNION ALL SELECT id FROM b")
        XCTAssertNotNil(node?.setOperation)
        XCTAssertEqual(node?.setOperation?.value.kind, .union)
        XCTAssertTrue(node?.setOperation?.value.all ?? false)
    }

    func testIntersect() {
        let node = selectNode("SELECT id FROM a INTERSECT SELECT id FROM b")
        XCTAssertNotNil(node?.setOperation)
        XCTAssertEqual(node?.setOperation?.value.kind, .intersect)
    }

    func testExcept() {
        let node = selectNode("SELECT id FROM a EXCEPT SELECT id FROM b")
        XCTAssertNotNil(node?.setOperation)
        XCTAssertEqual(node?.setOperation?.value.kind, .except)
    }

    // MARK: - INSERT

    func testInsertValues() {
        if case .insert(let node) = firstStatement("INSERT INTO users (name, email) VALUES ('Alice', 'alice@example.com')") {
            XCTAssertEqual(node.table, "users")
            XCTAssertEqual(node.columns, ["name", "email"])
            if case .values(let rows) = node.source {
                XCTAssertEqual(rows.count, 1)
                XCTAssertEqual(rows[0].count, 2)
            } else {
                XCTFail("Expected values source")
            }
        } else {
            XCTFail("Expected INSERT statement")
        }
    }

    func testInsertMultipleRows() {
        if case .insert(let node) = firstStatement("INSERT INTO users (name) VALUES ('Alice'), ('Bob'), ('Charlie')") {
            if case .values(let rows) = node.source {
                XCTAssertEqual(rows.count, 3)
            } else {
                XCTFail("Expected values source")
            }
        } else {
            XCTFail("Expected INSERT statement")
        }
    }

    func testInsertSelect() {
        if case .insert(let node) = firstStatement("INSERT INTO users_backup SELECT * FROM users") {
            XCTAssertEqual(node.table, "users_backup")
            XCTAssertNil(node.columns)
            if case .select = node.source {} else {
                XCTFail("Expected select source")
            }
        } else {
            XCTFail("Expected INSERT statement")
        }
    }

    func testInsertWithColumns() {
        if case .insert(let node) = firstStatement("INSERT INTO users (id, name, email) VALUES (1, 'Alice', 'a@b.com')") {
            XCTAssertEqual(node.columns, ["id", "name", "email"])
        } else {
            XCTFail("Expected INSERT statement")
        }
    }

    // MARK: - UPDATE

    func testUpdateBasic() {
        if case .update(let node) = firstStatement("UPDATE users SET name = 'Bob'") {
            XCTAssertEqual(node.table, "users")
            XCTAssertEqual(node.setClauses.count, 1)
            XCTAssertEqual(node.setClauses[0].column, "name")
            XCTAssertNil(node.whereClause)
        } else {
            XCTFail("Expected UPDATE statement")
        }
    }

    func testUpdateWhere() {
        if case .update(let node) = firstStatement("UPDATE users SET name = 'Bob' WHERE id = 1") {
            XCTAssertEqual(node.table, "users")
            XCTAssertNotNil(node.whereClause)
        } else {
            XCTFail("Expected UPDATE statement")
        }
    }

    func testUpdateMultipleSets() {
        if case .update(let node) = firstStatement("UPDATE users SET name = 'Bob', email = 'bob@example.com' WHERE id = 1") {
            XCTAssertEqual(node.setClauses.count, 2)
        } else {
            XCTFail("Expected UPDATE statement")
        }
    }

    // MARK: - DELETE

    func testDeleteBasic() {
        if case .delete(let node) = firstStatement("DELETE FROM users") {
            XCTAssertEqual(node.table, "users")
            XCTAssertNil(node.whereClause)
        } else {
            XCTFail("Expected DELETE statement")
        }
    }

    func testDeleteWhere() {
        if case .delete(let node) = firstStatement("DELETE FROM users WHERE id = 1") {
            XCTAssertEqual(node.table, "users")
            XCTAssertNotNil(node.whereClause)
        } else {
            XCTFail("Expected DELETE statement")
        }
    }

    // MARK: - CREATE TABLE

    func testCreateTableBasic() {
        let sql = "CREATE TABLE users (id INT PRIMARY KEY, name VARCHAR(255) NOT NULL, email TEXT UNIQUE)"
        if case .createTable(let node) = firstStatement(sql) {
            XCTAssertEqual(node.name, "users")
            XCTAssertEqual(node.columns.count, 3)
            XCTAssertEqual(node.columns[0].name, "id")
            XCTAssertTrue(node.columns[0].constraints.contains(.primaryKey))
            XCTAssertEqual(node.columns[1].name, "name")
            XCTAssertTrue(node.columns[1].constraints.contains(.notNull))
            XCTAssertEqual(node.columns[2].name, "email")
            XCTAssertTrue(node.columns[2].constraints.contains(.unique))
        } else {
            XCTFail("Expected CREATE TABLE statement")
        }
    }

    func testCreateTableIfNotExists() {
        let sql = "CREATE TABLE IF NOT EXISTS users (id INT)"
        if case .createTable(let node) = firstStatement(sql) {
            XCTAssertTrue(node.ifNotExists)
        } else {
            XCTFail("Expected CREATE TABLE statement")
        }
    }

    func testCreateTableWithDefault() {
        let sql = "CREATE TABLE users (active BOOLEAN DEFAULT TRUE)"
        if case .createTable(let node) = firstStatement(sql) {
            XCTAssertEqual(node.columns.count, 1)
            let constraints = node.columns[0].constraints
            XCTAssertTrue(constraints.contains(where: {
                if case .defaultValue = $0 { return true }
                return false
            }))
        } else {
            XCTFail("Expected CREATE TABLE statement")
        }
    }

    func testCreateTableWithForeignKey() {
        let sql = "CREATE TABLE orders (id INT, user_id INT REFERENCES users(id))"
        if case .createTable(let node) = firstStatement(sql) {
            let constraints = node.columns[1].constraints
            XCTAssertTrue(constraints.contains(where: {
                if case .references(let table, _, _, _) = $0, table == "users" { return true }
                return false
            }))
        } else {
            XCTFail("Expected CREATE TABLE statement")
        }
    }

    func testCreateTableWithCheck() {
        let sql = "CREATE TABLE users (age INT CHECK (age > 0))"
        if case .createTable(let node) = firstStatement(sql) {
            XCTAssertTrue(node.columns[0].constraints.contains(where: {
                if case .check = $0 { return true }
                return false
            }))
        } else {
            XCTFail("Expected CREATE TABLE statement")
        }
    }

    func testCreateTableTableConstraints() {
        let sql = "CREATE TABLE orders (id INT, user_id INT, PRIMARY KEY (id), FOREIGN KEY (user_id) REFERENCES users(id))"
        if case .createTable(let node) = firstStatement(sql) {
            XCTAssertEqual(node.constraints.count, 2)
            if case .primaryKey(let cols) = node.constraints[0] {
                XCTAssertEqual(cols, ["id"])
            }
            if case .foreignKey(let cols, let refTable, _, _, _) = node.constraints[1] {
                XCTAssertEqual(cols, ["user_id"])
                XCTAssertEqual(refTable, "users")
            }
        } else {
            XCTFail("Expected CREATE TABLE statement")
        }
    }

    // MARK: - DROP TABLE

    func testDropTable() {
        if case .dropTable(let node) = firstStatement("DROP TABLE users") {
            XCTAssertEqual(node.name, "users")
            XCTAssertFalse(node.ifExists)
        } else {
            XCTFail("Expected DROP TABLE statement")
        }
    }

    func testDropTableIfExists() {
        if case .dropTable(let node) = firstStatement("DROP TABLE IF EXISTS users") {
            XCTAssertEqual(node.name, "users")
            XCTAssertTrue(node.ifExists)
        } else {
            XCTFail("Expected DROP TABLE statement")
        }
    }

    // MARK: - Expression Precedence

    func testArithmeticPrecedence() {
        // 1 + 2 * 3 should parse as 1 + (2 * 3)
        let node = selectNode("SELECT 1 + 2 * 3")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .binary(let left, let op, let right, _) = expr {
                XCTAssertEqual(op, "+")
                if case .integerLiteral(let v, _) = left {
                    XCTAssertEqual(v, "1")
                }
                if case .binary(_, let innerOp, _, _) = right {
                    XCTAssertEqual(innerOp, "*")
                }
            } else {
                XCTFail("Expected binary expression")
            }
        }
    }

    func testComparisonExpression() {
        let node = selectNode("SELECT 1 = 2")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .binary(_, let op, _, _) = expr {
                XCTAssertEqual(op, "=")
            } else {
                XCTFail("Expected binary expression")
            }
        }
    }

    func testLogicalPrecedence() {
        // a AND b OR c should be (a AND b) OR c
        let node = selectNode("SELECT * FROM t WHERE a AND b OR c")
        if case .binary(_, let op, _, _) = node?.whereClause {
            XCTAssertEqual(op, "OR")
        } else {
            XCTFail("Expected OR as top-level operator")
        }
    }

    func testNotExpression() {
        let node = selectNode("SELECT NOT TRUE")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .unary(let op, _, _) = expr {
                XCTAssertEqual(op, "NOT")
            } else {
                XCTFail("Expected unary NOT")
            }
        }
    }

    func testUnaryMinus() {
        let node = selectNode("SELECT -1")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .unary(let op, _, _) = expr {
                XCTAssertEqual(op, "-")
            } else {
                XCTFail("Expected unary minus")
            }
        }
    }

    func testParenthesizedExpression() {
        let node = selectNode("SELECT (1 + 2) * 3")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .binary(let left, let op, _, _) = expr {
                XCTAssertEqual(op, "*")
                if case .parenthesized = left {} else {
                    XCTFail("Expected parenthesized left side")
                }
            } else {
                XCTFail("Expected binary expression")
            }
        }
    }

    func testConcatenation() {
        let node = selectNode("SELECT 'a' || 'b'")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .binary(_, let op, _, _) = expr {
                XCTAssertEqual(op, "||")
            }
        }
    }

    // MARK: - Function Calls

    func testFunctionCall() {
        let node = selectNode("SELECT UPPER(name) FROM users")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .functionCall(let name, let args, _, _) = expr {
                XCTAssertEqual(name, "UPPER")
                XCTAssertEqual(args.count, 1)
            } else {
                XCTFail("Expected function call")
            }
        }
    }

    func testFunctionCallMultipleArgs() {
        let node = selectNode("SELECT COALESCE(a, b, c)")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .functionCall(let name, let args, _, _) = expr {
                XCTAssertEqual(name, "COALESCE")
                XCTAssertEqual(args.count, 3)
            } else {
                XCTFail("Expected function call")
            }
        }
    }

    func testCountStar() {
        let node = selectNode("SELECT COUNT(*)")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .aggregate(let name, let arg, _, _) = expr {
                XCTAssertEqual(name, "COUNT")
                XCTAssertNil(arg)
            } else {
                XCTFail("Expected aggregate: got \(expr)")
            }
        }
    }

    func testCountDistinct() {
        let node = selectNode("SELECT COUNT(DISTINCT name)")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .aggregate(let name, _, let isDistinct, _) = expr {
                XCTAssertEqual(name, "COUNT")
                XCTAssertTrue(isDistinct)
            } else {
                XCTFail("Expected aggregate")
            }
        }
    }

    func testSumAggregate() {
        let node = selectNode("SELECT SUM(amount)")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .aggregate(let name, _, _, _) = expr {
                XCTAssertEqual(name, "SUM")
            } else {
                XCTFail("Expected aggregate")
            }
        }
    }

    // MARK: - CASE WHEN

    func testCaseWhen() {
        let node = selectNode("SELECT CASE WHEN x > 0 THEN 'positive' ELSE 'non-positive' END")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .caseExpr(let operand, let whens, let elseExpr, _) = expr {
                XCTAssertNil(operand)
                XCTAssertEqual(whens.count, 1)
                XCTAssertNotNil(elseExpr)
            } else {
                XCTFail("Expected CASE expression")
            }
        }
    }

    func testSimpleCase() {
        let node = selectNode("SELECT CASE status WHEN 1 THEN 'active' WHEN 2 THEN 'inactive' END")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .caseExpr(let operand, let whens, let elseExpr, _) = expr {
                XCTAssertNotNil(operand)
                XCTAssertEqual(whens.count, 2)
                XCTAssertNil(elseExpr)
            } else {
                XCTFail("Expected CASE expression")
            }
        }
    }

    // MARK: - CAST

    func testCast() {
        let node = selectNode("SELECT CAST(id AS VARCHAR)")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .cast(_, let dataType, _) = expr {
                XCTAssertEqual(dataType, "VARCHAR")
            } else {
                XCTFail("Expected CAST expression")
            }
        }
    }

    func testCastWithPrecision() {
        let node = selectNode("SELECT CAST(price AS DECIMAL(10, 2))")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .cast(_, let dataType, _) = expr {
                XCTAssertTrue(dataType.contains("DECIMAL"))
            } else {
                XCTFail("Expected CAST expression")
            }
        }
    }

    // MARK: - IN

    func testInList() {
        let node = selectNode("SELECT * FROM users WHERE id IN (1, 2, 3)")
        if case .inList(_, let items, let negated, _) = node?.whereClause {
            XCTAssertEqual(items.count, 3)
            XCTAssertFalse(negated)
        } else {
            XCTFail("Expected IN expression")
        }
    }

    func testNotInList() {
        let node = selectNode("SELECT * FROM users WHERE id NOT IN (1, 2)")
        if case .inList(_, _, let negated, _) = node?.whereClause {
            XCTAssertTrue(negated)
        } else {
            XCTFail("Expected NOT IN expression")
        }
    }

    func testInSubquery() {
        let node = selectNode("SELECT * FROM users WHERE id IN (SELECT user_id FROM orders)")
        if case .inSubquery(_, _, let negated, _) = node?.whereClause {
            XCTAssertFalse(negated)
        } else {
            XCTFail("Expected IN subquery")
        }
    }

    // MARK: - BETWEEN

    func testBetween() {
        let node = selectNode("SELECT * FROM users WHERE age BETWEEN 18 AND 65")
        if case .between(_, _, _, let negated, _) = node?.whereClause {
            XCTAssertFalse(negated)
        } else {
            XCTFail("Expected BETWEEN expression")
        }
    }

    func testNotBetween() {
        let node = selectNode("SELECT * FROM users WHERE age NOT BETWEEN 18 AND 65")
        if case .between(_, _, _, let negated, _) = node?.whereClause {
            XCTAssertTrue(negated)
        } else {
            XCTFail("Expected NOT BETWEEN expression")
        }
    }

    // MARK: - LIKE

    func testLike() {
        let node = selectNode("SELECT * FROM users WHERE name LIKE '%Alice%'")
        if case .like(_, _, _, let negated, _) = node?.whereClause {
            XCTAssertFalse(negated)
        } else {
            XCTFail("Expected LIKE expression")
        }
    }

    func testNotLike() {
        let node = selectNode("SELECT * FROM users WHERE name NOT LIKE '%Bob%'")
        if case .like(_, _, _, let negated, _) = node?.whereClause {
            XCTAssertTrue(negated)
        } else {
            XCTFail("Expected NOT LIKE expression")
        }
    }

    func testLikeWithEscape() {
        let node = selectNode("SELECT * FROM t WHERE name LIKE '%\\%%' ESCAPE '\\'")
        if case .like(_, _, let escape, _, _) = node?.whereClause {
            XCTAssertNotNil(escape)
        } else {
            XCTFail("Expected LIKE with ESCAPE")
        }
    }

    // MARK: - IS NULL

    func testIsNull() {
        let node = selectNode("SELECT * FROM users WHERE email IS NULL")
        if case .isNull(_, let negated, _) = node?.whereClause {
            XCTAssertFalse(negated)
        } else {
            XCTFail("Expected IS NULL expression")
        }
    }

    func testIsNotNull() {
        let node = selectNode("SELECT * FROM users WHERE email IS NOT NULL")
        if case .isNull(_, let negated, _) = node?.whereClause {
            XCTAssertTrue(negated)
        } else {
            XCTFail("Expected IS NOT NULL expression")
        }
    }

    // MARK: - EXISTS

    func testExists() {
        let node = selectNode("SELECT * FROM users WHERE EXISTS (SELECT 1 FROM orders WHERE orders.user_id = users.id)")
        if case .exists = node?.whereClause {} else {
            XCTFail("Expected EXISTS expression")
        }
    }

    // MARK: - Subquery

    func testSubquery() {
        let node = selectNode("SELECT * FROM users WHERE id = (SELECT MAX(id) FROM users)")
        if case .binary(_, _, let right, _) = node?.whereClause {
            if case .subquery = right {} else {
                XCTFail("Expected subquery on right side")
            }
        }
    }

    // MARK: - Literals

    func testStringLiteral() {
        let node = selectNode("SELECT 'hello'")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .stringLiteral(let val, _) = expr {
                XCTAssertEqual(val, "hello")
            } else {
                XCTFail("Expected string literal")
            }
        }
    }

    func testIntegerLiteral() {
        let node = selectNode("SELECT 42")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .integerLiteral(let val, _) = expr {
                XCTAssertEqual(val, "42")
            } else {
                XCTFail("Expected integer literal")
            }
        }
    }

    func testDecimalLiteral() {
        let node = selectNode("SELECT 3.14")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .decimalLiteral(let val, _) = expr {
                XCTAssertEqual(val, "3.14")
            } else {
                XCTFail("Expected decimal literal")
            }
        }
    }

    func testBoolLiteralTrue() {
        let node = selectNode("SELECT TRUE")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .boolLiteral(let val, _) = expr {
                XCTAssertTrue(val)
            } else {
                XCTFail("Expected bool literal")
            }
        }
    }

    func testNullLiteral() {
        let node = selectNode("SELECT NULL")
        if case .expr(let expr, _) = node?.columns[0] {
            if case .nullLiteral = expr {} else {
                XCTFail("Expected NULL literal")
            }
        }
    }

    // MARK: - Placeholders

    func testQuestionMarkPlaceholder() {
        let node = selectNode("SELECT * FROM users WHERE id = ?")
        if case .binary(_, _, let right, _) = node?.whereClause {
            if case .placeholder(let val, _) = right {
                XCTAssertEqual(val, "?")
            }
        }
    }

    // MARK: - WITH (CTE)

    func testWithCTE() {
        let sql = "WITH active_users AS (SELECT * FROM users WHERE active = TRUE) SELECT * FROM active_users"
        let node = selectNode(sql)
        XCTAssertNotNil(node?.withClause)
        XCTAssertEqual(node?.withClause?.ctes.count, 1)
        XCTAssertEqual(node?.withClause?.ctes[0].name, "active_users")
        XCTAssertFalse(node?.withClause?.isRecursive ?? true)
    }

    func testWithRecursiveCTE() {
        let sql = "WITH RECURSIVE nums AS (SELECT 1 AS n UNION SELECT n + 1 FROM nums WHERE n < 10) SELECT * FROM nums"
        let node = selectNode(sql)
        XCTAssertNotNil(node?.withClause)
        XCTAssertTrue(node?.withClause?.isRecursive ?? false)
        XCTAssertEqual(node?.withClause?.ctes[0].name, "nums")
    }

    func testWithMultipleCTEs() {
        let sql = "WITH a AS (SELECT 1), b AS (SELECT 2) SELECT * FROM a, b"
        let node = selectNode(sql)
        XCTAssertEqual(node?.withClause?.ctes.count, 2)
    }

    func testWithCTEColumns() {
        let sql = "WITH cte (x, y) AS (SELECT 1, 2) SELECT * FROM cte"
        let node = selectNode(sql)
        XCTAssertEqual(node?.withClause?.ctes[0].columns, ["x", "y"])
    }

    // MARK: - Multi-Statement

    func testMultipleStatements() {
        let result = parse("SELECT 1; SELECT 2")
        XCTAssertEqual(result.statements.count, 2)
        if case .select = result.statements[0] {} else {
            XCTFail("Expected SELECT")
        }
        if case .select = result.statements[1] {} else {
            XCTFail("Expected SELECT")
        }
    }

    func testMultipleStatementTypes() {
        let sql = "INSERT INTO t (a) VALUES (1); SELECT * FROM t; DELETE FROM t WHERE a = 1"
        let result = parse(sql)
        XCTAssertEqual(result.statements.count, 3)
        if case .insert = result.statements[0] {} else { XCTFail("Expected INSERT") }
        if case .select = result.statements[1] {} else { XCTFail("Expected SELECT") }
        if case .delete = result.statements[2] {} else { XCTFail("Expected DELETE") }
    }

    func testEmptyStatementBetween() {
        let result = parse("SELECT 1;; SELECT 2")
        // Should have 3 statements: SELECT, empty, SELECT
        let stmts = result.statements
        XCTAssertTrue(stmts.count >= 2) // at least 2 SELECTs
        let selectCount = stmts.filter {
            if case .select = $0 { return true }
            return false
        }.count
        XCTAssertEqual(selectCount, 2)
    }

    // MARK: - Error Recovery

    func testErrorRecoveryInvalidStatement() {
        let result = parse("INVALID SQL; SELECT 1")
        XCTAssertTrue(result.hasErrors)
        let stmts = result.statements
        // Should have error node + valid SELECT
        XCTAssertTrue(stmts.count >= 2)
        let hasError = stmts.contains {
            if case .error = $0 { return true }
            return false
        }
        XCTAssertTrue(hasError)
        let hasSelect = stmts.contains {
            if case .select = $0 { return true }
            return false
        }
        XCTAssertTrue(hasSelect)
    }

    func testErrorRecoverySkipsToSemicolon() {
        let result = parse("GARBAGE TOKENS HERE; SELECT 1")
        XCTAssertTrue(result.hasErrors)
        let stmts = result.statements
        let hasSelect = stmts.contains {
            if case .select = $0 { return true }
            return false
        }
        XCTAssertTrue(hasSelect)
    }

    func testErrorRecoveryContinuesParsing() {
        let result = parse("SELECT 1; INVALID; SELECT 2")
        let stmts = result.statements
        let selectCount = stmts.filter {
            if case .select = $0 { return true }
            return false
        }.count
        XCTAssertEqual(selectCount, 2)
    }

    // MARK: - Edge Cases

    func testDeeplyNestedParentheses() {
        // Build a deeply nested expression
        let depth = 100
        let open = String(repeating: "(", count: depth)
        let close = String(repeating: ")", count: depth)
        let sql = "SELECT \(open)1\(close)"
        let result = parse(sql)
        // Should not crash
        XCTAssertNotNil(result.value)
    }

    func testComplexQuery() {
        let sql = """
        SELECT u.id, u.name, COUNT(o.id) AS order_count
        FROM users u
        LEFT JOIN orders o ON u.id = o.user_id
        WHERE u.active = TRUE
        GROUP BY u.id, u.name
        HAVING COUNT(o.id) > 5
        ORDER BY order_count DESC
        LIMIT 10
        """
        let node = selectNode(sql)
        XCTAssertNotNil(node)
        XCTAssertEqual(node?.columns.count, 3)
        XCTAssertNotNil(node?.from)
        XCTAssertEqual(node?.joins.count, 1)
        XCTAssertNotNil(node?.whereClause)
        XCTAssertNotNil(node?.groupBy)
        XCTAssertNotNil(node?.having)
        XCTAssertNotNil(node?.orderBy)
        XCTAssertNotNil(node?.limit)
    }

    // MARK: - Round Trip

    func testTokenRoundTrip() {
        let sql = "SELECT id, name FROM users WHERE active = TRUE"
        let parser = SqlParser()
        let result = parser.parse(sql)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, sql)
    }

    func testTokenRoundTripWithComments() {
        let sql = "SELECT /* get all */ * FROM users -- main table"
        let parser = SqlParser()
        let result = parser.parse(sql)
        let reconstructed = result.tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, sql)
    }

    // MARK: - Tokenize API

    func testTokenizeAPI() {
        let parser = SqlParser()
        let tokens = parser.tokenize("SELECT 1")
        XCTAssertTrue(tokens.count > 0)
        let nonEof = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEof.count, 2) // SELECT and 1
    }

    // MARK: - Init conformance

    func testDefaultInit() {
        let parser = SqlParser()
        XCTAssertEqual(parser.dialect, .ansi)
    }

    func testDialectInit() {
        let parser = SqlParser(dialect: .mysql)
        XCTAssertEqual(parser.dialect, .mysql)
    }

    // MARK: - Comprehensive SELECT features test

    func testSelectFromSubquery() {
        let sql = "SELECT * FROM (SELECT id FROM users) AS sub"
        let node = selectNode(sql)
        XCTAssertNotNil(node)
        if case .subquery = node?.from?.table {} else {
            XCTFail("Expected subquery in FROM")
        }
    }

    func testSelectExpressionArithmetic() {
        let node = selectNode("SELECT price * quantity AS total FROM items")
        if case .expr(let expr, let alias) = node?.columns[0] {
            XCTAssertEqual(alias, "total")
            if case .binary(_, let op, _, _) = expr {
                XCTAssertEqual(op, "*")
            }
        }
    }

    // MARK: - Not Equals

    func testNotEquals() {
        let node = selectNode("SELECT * FROM users WHERE status != 'inactive'")
        if case .binary(_, let op, _, _) = node?.whereClause {
            XCTAssertEqual(op, "!=")
        } else {
            XCTFail("Expected != comparison")
        }
    }

    // MARK: - Multiple aggregates

    func testMultipleAggregates() {
        let node = selectNode("SELECT MIN(a), MAX(b), AVG(c) FROM t")
        XCTAssertEqual(node?.columns.count, 3)
    }
}
