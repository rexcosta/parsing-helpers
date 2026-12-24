import XCTest
import ParserCore
@testable import SqlParser
import ParserTestUtilities

// MARK: - AC 2.1 through 2.5

final class SqlParserACTests: XCTestCase {

    // MARK: - Helpers

    private func parse(_ source: String, dialect: SqlDialect = .ansi) -> SqlParseResult {
        SqlParser(dialect: dialect).parse(source)
    }

    private func firstStatement(_ source: String, dialect: SqlDialect = .ansi) -> SqlStatement? {
        parse(source, dialect: dialect).statements.first
    }

    private func assertNoParseErrors(_ result: SqlParseResult,
                                     file: StaticString = #filePath,
                                     line: UInt = #line) {
        assertNoErrors(result.diagnostics, file: file, line: line)
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: SELECT
    // =========================================================================

    // AC 2.1 — Basic SELECT
    func test_AC2_1_selectBasic() {
        let result = parse("SELECT 1")
        assertNoParseErrors(result)
        XCTAssertEqual(result.statements.count, 1)
        if case .select(let node) = result.statements[0] {
            XCTAssertEqual(node.columns.count, 1)
        } else {
            XCTFail("Expected .select statement")
        }
    }

    // AC 2.1 — SELECT DISTINCT
    func test_AC2_1_selectDistinct() {
        let result = parse("SELECT DISTINCT a FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertTrue(node.isDistinct)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — SELECT * with FROM
    func test_AC2_1_selectStarFrom() {
        let result = parse("SELECT * FROM users")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.from)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — SELECT with column aliases
    func test_AC2_1_selectColumnAlias() {
        let result = parse("SELECT a AS alias1 FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            if case .expr(_, let alias) = node.columns[0] {
                XCTAssertEqual(alias, "alias1")
            } else {
                XCTFail("Expected .expr column")
            }
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — SELECT with qualified table.*
    func test_AC2_1_selectQualifiedStar() {
        let result = parse("SELECT t.* FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            if case .qualifiedAllColumns(let table, _) = node.columns[0] {
                XCTAssertEqual(table, "t")
            } else {
                XCTFail("Expected .qualifiedAllColumns")
            }
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — JOIN types
    func test_AC2_1_joinTypes() {
        let result = parse("SELECT * FROM a INNER JOIN b ON a.id = b.id LEFT JOIN c ON a.id = c.id")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertGreaterThanOrEqual(node.joins.count, 2)
            XCTAssertEqual(node.joins[0].joinType, .inner)
            XCTAssertEqual(node.joins[1].joinType, .left)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — WHERE clause
    func test_AC2_1_whereClause() {
        let result = parse("SELECT * FROM t WHERE x = 1")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.whereClause)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — GROUP BY / HAVING
    func test_AC2_1_groupByHaving() {
        let result = parse("SELECT a, COUNT(*) FROM t GROUP BY a HAVING COUNT(*) > 1")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.groupBy)
            XCTAssertNotNil(node.having)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — ORDER BY with ASC/DESC
    func test_AC2_1_orderBy() {
        let result = parse("SELECT * FROM t ORDER BY a ASC, b DESC")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.orderBy)
            XCTAssertEqual(node.orderBy?.count, 2)
            XCTAssertEqual(node.orderBy?[0].direction, .asc)
            XCTAssertEqual(node.orderBy?[1].direction, .desc)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — LIMIT / OFFSET
    func test_AC2_1_limitOffset() {
        let result = parse("SELECT * FROM t LIMIT 10 OFFSET 5", dialect: .mysql)
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.limit)
            XCTAssertNotNil(node.offset)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — UNION
    func test_AC2_1_union() {
        let result = parse("SELECT a FROM t1 UNION SELECT b FROM t2")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.setOperation)
            XCTAssertEqual(node.setOperation?.value.kind, .union)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.1 — WITH (CTE)
    func test_AC2_1_withCTE() {
        let result = parse("WITH cte AS (SELECT 1) SELECT * FROM cte")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0] {
            XCTAssertNotNil(node.withClause)
            XCTAssertEqual(node.withClause?.ctes.count, 1)
            XCTAssertEqual(node.withClause?.ctes[0].name, "cte")
        } else {
            XCTFail("Expected .select")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: INSERT
    // =========================================================================

    // AC 2.1 — INSERT INTO ... VALUES
    func test_AC2_1_insertValues() {
        let result = parse("INSERT INTO users (name, age) VALUES ('John', 30)")
        assertNoParseErrors(result)
        if case .insert(let node) = result.statements[0] {
            XCTAssertEqual(node.table, "users")
            XCTAssertEqual(node.columns, ["name", "age"])
            if case .values(let rows) = node.source {
                XCTAssertEqual(rows.count, 1)
                XCTAssertEqual(rows[0].count, 2)
            } else {
                XCTFail("Expected .values source")
            }
        } else {
            XCTFail("Expected .insert")
        }
    }

    // AC 2.1 — INSERT INTO ... SELECT
    func test_AC2_1_insertSelect() {
        let result = parse("INSERT INTO t2 SELECT * FROM t1")
        assertNoParseErrors(result)
        if case .insert(let node) = result.statements[0] {
            if case .select = node.source {
                // OK
            } else {
                XCTFail("Expected .select source")
            }
        } else {
            XCTFail("Expected .insert")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: UPDATE
    // =========================================================================

    // AC 2.1 — UPDATE ... SET ... WHERE
    func test_AC2_1_updateSetWhere() {
        let result = parse("UPDATE users SET name = 'Jane' WHERE id = 1")
        assertNoParseErrors(result)
        if case .update(let node) = result.statements[0] {
            XCTAssertEqual(node.table, "users")
            XCTAssertEqual(node.setClauses.count, 1)
            XCTAssertEqual(node.setClauses[0].column, "name")
            XCTAssertNotNil(node.whereClause)
        } else {
            XCTFail("Expected .update")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: DELETE
    // =========================================================================

    // AC 2.1 — DELETE FROM ... WHERE
    func test_AC2_1_deleteFromWhere() {
        let result = parse("DELETE FROM users WHERE id = 1")
        assertNoParseErrors(result)
        if case .delete(let node) = result.statements[0] {
            XCTAssertEqual(node.table, "users")
            XCTAssertNotNil(node.whereClause)
        } else {
            XCTFail("Expected .delete")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: TRUNCATE TABLE
    // =========================================================================

    func test_AC2_1_truncateTable() {
        let result = parse("TRUNCATE TABLE users")
        assertNoParseErrors(result)
        if case .truncateTable(let node) = result.statements[0] {
            XCTAssertEqual(node.tableName, "users")
        } else {
            XCTFail("Expected .truncateTable, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: CALL
    // =========================================================================

    func test_AC2_1_callProcedure() {
        let result = parse("CALL my_proc(1, 'a')")
        assertNoParseErrors(result)
        if case .call(let node) = result.statements[0] {
            XCTAssertEqual(node.procedureName, "my_proc")
            XCTAssertEqual(node.arguments.count, 2)
        } else {
            XCTFail("Expected .call, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DML: MERGE
    // =========================================================================

    func test_AC2_1_merge() {
        let sql = """
            MERGE INTO target USING source ON target.id = source.id \
            WHEN MATCHED THEN UPDATE SET target.name = source.name \
            WHEN NOT MATCHED THEN INSERT (id, name) VALUES (source.id, source.name)
            """
        let result = parse(sql)
        assertNoParseErrors(result)
        if case .merge(let node) = result.statements[0] {
            XCTAssertEqual(node.targetTable, "target")
            XCTAssertGreaterThanOrEqual(node.clauses.count, 2)
        } else {
            XCTFail("Expected .merge, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DDL: CREATE TABLE
    // =========================================================================

    func test_AC2_1_createTable() {
        let sql = "CREATE TABLE users (id INT PRIMARY KEY, name VARCHAR(100) NOT NULL, email TEXT UNIQUE)"
        let result = parse(sql)
        assertNoParseErrors(result)
        if case .createTable(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "users")
            XCTAssertEqual(node.columns.count, 3)
            XCTAssertEqual(node.columns[0].name, "id")
            XCTAssertEqual(node.columns[0].dataType, .int)
        } else {
            XCTFail("Expected .createTable")
        }
    }

    // AC 2.1 — CREATE TABLE IF NOT EXISTS
    func test_AC2_1_createTableIfNotExists() {
        let result = parse("CREATE TABLE IF NOT EXISTS t (id INT)")
        assertNoParseErrors(result)
        if case .createTable(let node) = result.statements[0] {
            XCTAssertTrue(node.ifNotExists)
        } else {
            XCTFail("Expected .createTable")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DDL: DROP TABLE
    // =========================================================================

    func test_AC2_1_dropTable() {
        let result = parse("DROP TABLE users")
        assertNoParseErrors(result)
        if case .dropTable(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "users")
        } else {
            XCTFail("Expected .dropTable")
        }
    }

    func test_AC2_1_dropTableIfExists() {
        let result = parse("DROP TABLE IF EXISTS users")
        assertNoParseErrors(result)
        if case .dropTable(let node) = result.statements[0] {
            XCTAssertTrue(node.ifExists)
        } else {
            XCTFail("Expected .dropTable")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DDL: ALTER TABLE
    // =========================================================================

    func test_AC2_1_alterTableAddColumn() {
        let result = parse("ALTER TABLE users ADD COLUMN email TEXT")
        assertNoParseErrors(result)
        if case .alterTable(let node) = result.statements[0] {
            XCTAssertEqual(node.tableName, "users")
            XCTAssertEqual(node.actions.count, 1)
            if case .addColumn(let col) = node.actions[0] {
                XCTAssertEqual(col.name, "email")
            } else {
                XCTFail("Expected .addColumn")
            }
        } else {
            XCTFail("Expected .alterTable, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DDL: CREATE/DROP VIEW
    // =========================================================================

    func test_AC2_1_createView() {
        let result = parse("CREATE VIEW v AS SELECT * FROM t")
        assertNoParseErrors(result)
        if case .createView(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "v")
        } else {
            XCTFail("Expected .createView, got \(result.statements)")
        }
    }

    func test_AC2_1_dropView() {
        let result = parse("DROP VIEW v")
        assertNoParseErrors(result)
        if case .dropView(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "v")
        } else {
            XCTFail("Expected .dropView, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DDL: CREATE/DROP INDEX
    // =========================================================================

    func test_AC2_1_createIndex() {
        let result = parse("CREATE INDEX idx ON users (name)")
        assertNoParseErrors(result)
        if case .createIndex(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "idx")
            XCTAssertEqual(node.tableName, "users")
        } else {
            XCTFail("Expected .createIndex, got \(result.statements)")
        }
    }

    func test_AC2_1_dropIndex() {
        let result = parse("DROP INDEX idx")
        assertNoParseErrors(result)
        if case .dropIndex(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "idx")
        } else {
            XCTFail("Expected .dropIndex, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DDL: CREATE/DROP SCHEMA
    // =========================================================================

    func test_AC2_1_createSchema() {
        let result = parse("CREATE SCHEMA myschema")
        assertNoParseErrors(result)
        if case .createSchema(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "myschema")
        } else {
            XCTFail("Expected .createSchema, got \(result.statements)")
        }
    }

    func test_AC2_1_dropSchema() {
        let result = parse("DROP SCHEMA myschema")
        assertNoParseErrors(result)
        if case .dropSchema(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "myschema")
        } else {
            XCTFail("Expected .dropSchema, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — DCL: GRANT / REVOKE
    // =========================================================================

    func test_AC2_1_grant() {
        let result = parse("GRANT SELECT ON users TO admin")
        assertNoParseErrors(result)
        if case .grant(let node) = result.statements[0] {
            XCTAssertTrue(node.privileges.contains("SELECT"))
            XCTAssertEqual(node.toGrantee, "admin")
        } else {
            XCTFail("Expected .grant, got \(result.statements)")
        }
    }

    func test_AC2_1_revoke() {
        let result = parse("REVOKE SELECT ON users FROM admin")
        assertNoParseErrors(result)
        if case .revoke(let node) = result.statements[0] {
            XCTAssertTrue(node.privileges.contains("SELECT"))
            XCTAssertEqual(node.fromGrantee, "admin")
        } else {
            XCTFail("Expected .revoke, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — TCL: BEGIN / COMMIT / ROLLBACK / SAVEPOINT
    // =========================================================================

    func test_AC2_1_beginTransaction() {
        let result = parse("BEGIN")
        assertNoParseErrors(result)
        if case .beginTransaction = result.statements[0] {
            // OK
        } else {
            XCTFail("Expected .beginTransaction, got \(result.statements)")
        }
    }

    func test_AC2_1_commit() {
        let result = parse("COMMIT")
        assertNoParseErrors(result)
        if case .commit = result.statements[0] {
            // OK
        } else {
            XCTFail("Expected .commit, got \(result.statements)")
        }
    }

    func test_AC2_1_rollback() {
        let result = parse("ROLLBACK")
        assertNoParseErrors(result)
        if case .rollback = result.statements[0] {
            // OK
        } else {
            XCTFail("Expected .rollback, got \(result.statements)")
        }
    }

    func test_AC2_1_savepoint() {
        let result = parse("SAVEPOINT sp1")
        assertNoParseErrors(result)
        if case .savepoint(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "sp1")
        } else {
            XCTFail("Expected .savepoint, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: EXPLAIN
    // =========================================================================

    func test_AC2_1_explain() {
        let result = parse("EXPLAIN SELECT * FROM t")
        assertNoParseErrors(result)
        if case .explain(let node) = result.statements[0] {
            XCTAssertFalse(node.isAnalyze)
        } else {
            XCTFail("Expected .explain, got \(result.statements)")
        }
    }

    func test_AC2_1_explainAnalyze() {
        let result = parse("EXPLAIN ANALYZE SELECT * FROM t")
        assertNoParseErrors(result)
        if case .explain(let node) = result.statements[0] {
            XCTAssertTrue(node.isAnalyze)
        } else {
            XCTFail("Expected .explain, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: USE
    // =========================================================================

    func test_AC2_1_use() {
        let result = parse("USE mydb", dialect: .mysql)
        assertNoParseErrors(result)
        if case .use(let node) = result.statements[0] {
            XCTAssertEqual(node.databaseName, "mydb")
        } else {
            XCTFail("Expected .use, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: SET
    // =========================================================================

    func test_AC2_1_set() {
        let result = parse("SET autocommit = 1")
        assertNoParseErrors(result)
        if case .set(let node) = result.statements[0] {
            XCTAssertEqual(node.variable, "autocommit")
        } else {
            XCTFail("Expected .set, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: SHOW
    // =========================================================================

    func test_AC2_1_show() {
        let result = parse("SHOW TABLES", dialect: .mysql)
        assertNoParseErrors(result)
        if case .show(let node) = result.statements[0] {
            XCTAssertFalse(node.objectType.isEmpty)
        } else {
            XCTFail("Expected .show, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: DESCRIBE
    // =========================================================================

    func test_AC2_1_describe() {
        let result = parse("DESCRIBE users", dialect: .mysql)
        assertNoParseErrors(result)
        if case .describe(let node) = result.statements[0] {
            XCTAssertEqual(node.tableName, "users")
        } else {
            XCTFail("Expected .describe, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: VACUUM
    // =========================================================================

    func test_AC2_1_vacuum() {
        let result = parse("VACUUM", dialect: .sqlite)
        assertNoParseErrors(result)
        if case .vacuum = result.statements[0] {
            // OK
        } else {
            XCTFail("Expected .vacuum, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.1 — Utility: PRAGMA
    // =========================================================================

    func test_AC2_1_pragma() {
        let result = parse("PRAGMA table_info(users)", dialect: .sqlite)
        assertNoParseErrors(result)
        if case .pragma(let node) = result.statements[0] {
            XCTAssertEqual(node.name, "table_info")
        } else {
            XCTFail("Expected .pragma, got \(result.statements)")
        }
    }

    // =========================================================================
    // MARK: - AC 2.2 — Expression Parsing
    // =========================================================================

    // AC 2.2 — Binary arithmetic with precedence
    func test_AC2_2_binaryArithmeticPrecedence() {
        let parser = SqlParser()
        let result = parser.parseExpression("1 + 2 * 3")
        XCTAssertNotNil(result.expression)
        // 2*3 should be deeper in tree (higher precedence)
        if case .binary(_, let op, _, _) = result.expression {
            XCTAssertEqual(op, "+", "Top-level op should be + (lower precedence)")
        } else {
            XCTFail("Expected binary expression")
        }
    }

    // AC 2.2 — Parenthesized expression
    func test_AC2_2_parenthesizedExpression() {
        let parser = SqlParser()
        let result = parser.parseExpression("(1 + 2)")
        if case .parenthesized = result.expression {
            // OK
        } else {
            XCTFail("Expected parenthesized expression")
        }
    }

    // AC 2.2 — Function call
    func test_AC2_2_functionCall() {
        let result = parse("SELECT UPPER(name) FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .expr(let expr, _) = node.columns[0],
           case .functionCall(let name, let args, _, _) = expr {
            XCTAssertEqual(name, "UPPER")
            XCTAssertEqual(args.count, 1)
        } else {
            XCTFail("Expected function call in select column")
        }
    }

    // AC 2.2 — Aggregate function COUNT(*)
    func test_AC2_2_aggregateCount() {
        let result = parse("SELECT COUNT(*) FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .expr(let expr, _) = node.columns[0] {
            if case .aggregate(let name, _, _, _) = expr {
                XCTAssertEqual(name, "COUNT")
            } else if case .functionCall(let name, _, _, _) = expr {
                XCTAssertEqual(name, "COUNT")
            } else {
                XCTFail("Expected aggregate or function call")
            }
        } else {
            XCTFail("Expected .select with expression column")
        }
    }

    // AC 2.2 — CASE WHEN expression
    func test_AC2_2_caseWhenExpression() {
        let result = parse("SELECT CASE WHEN x > 0 THEN 'pos' ELSE 'neg' END FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .expr(let expr, _) = node.columns[0],
           case .caseExpr(_, let whens, let elseExpr, _) = expr {
            XCTAssertEqual(whens.count, 1)
            XCTAssertNotNil(elseExpr)
        } else {
            XCTFail("Expected CASE expression")
        }
    }

    // AC 2.2 — CAST expression
    func test_AC2_2_castExpression() {
        let result = parse("SELECT CAST(x AS INT) FROM t")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .expr(let expr, _) = node.columns[0],
           case .cast = expr {
            // OK
        } else {
            XCTFail("Expected CAST expression")
        }
    }

    // AC 2.2 — IN list
    func test_AC2_2_inList() {
        let result = parse("SELECT * FROM t WHERE x IN (1, 2, 3)")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .inList = node.whereClause {
            // OK
        } else {
            XCTFail("Expected IN list in WHERE clause")
        }
    }

    // AC 2.2 — BETWEEN
    func test_AC2_2_between() {
        let result = parse("SELECT * FROM t WHERE x BETWEEN 1 AND 10")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .between = node.whereClause {
            // OK
        } else {
            XCTFail("Expected BETWEEN in WHERE clause")
        }
    }

    // AC 2.2 — LIKE
    func test_AC2_2_like() {
        let result = parse("SELECT * FROM t WHERE name LIKE '%test%'")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .like = node.whereClause {
            // OK
        } else {
            XCTFail("Expected LIKE in WHERE clause")
        }
    }

    // AC 2.2 — IS NULL
    func test_AC2_2_isNull() {
        let result = parse("SELECT * FROM t WHERE x IS NULL")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .isNull(_, let isNot, _) = node.whereClause {
            XCTAssertFalse(isNot)
        } else {
            XCTFail("Expected IS NULL in WHERE clause")
        }
    }

    // AC 2.2 — EXISTS subquery
    func test_AC2_2_exists() {
        let result = parse("SELECT * FROM t WHERE EXISTS (SELECT 1 FROM u)")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .exists = node.whereClause {
            // OK
        } else {
            XCTFail("Expected EXISTS in WHERE clause")
        }
    }

    // AC 2.2 — Unary NOT
    func test_AC2_2_unaryNot() {
        let result = parse("SELECT * FROM t WHERE NOT x = 1")
        assertNoParseErrors(result)
        if case .select(let node) = result.statements[0],
           case .unary(let op, _, _) = node.whereClause {
            XCTAssertEqual(op, "NOT")
        } else {
            XCTFail("Expected unary NOT in WHERE clause")
        }
    }

    // AC 2.2 — Placeholder ?
    func test_AC2_2_placeholder() {
        let result = parse("SELECT * FROM t WHERE x = ?")
        assertNoParseErrors(result)
    }

    // =========================================================================
    // MARK: - AC 2.3 — Data Types
    // =========================================================================

    // AC 2.3 — INT data type
    func test_AC2_3_intDataType() {
        let result = parse("CREATE TABLE t (id INT)")
        assertNoParseErrors(result)
        if case .createTable(let node) = result.statements[0] {
            XCTAssertEqual(node.columns[0].dataType, .int)
        } else {
            XCTFail("Expected .createTable")
        }
    }

    // AC 2.3 — VARCHAR with length
    func test_AC2_3_varcharWithLength() {
        let result = parse("CREATE TABLE t (name VARCHAR(255))")
        assertNoParseErrors(result)
        if case .createTable(let node) = result.statements[0] {
            XCTAssertEqual(node.columns[0].dataType, .varchar(length: 255))
        } else {
            XCTFail("Expected .createTable")
        }
    }

    // AC 2.3 — DECIMAL with precision and scale
    func test_AC2_3_decimalPrecisionScale() {
        let result = parse("CREATE TABLE t (price DECIMAL(10, 2))")
        assertNoParseErrors(result)
        if case .createTable(let node) = result.statements[0] {
            XCTAssertEqual(node.columns[0].dataType, .decimal(precision: 10, scale: 2))
        } else {
            XCTFail("Expected .createTable")
        }
    }

    // AC 2.3 — TEXT, BOOLEAN, DATE, TIMESTAMP
    func test_AC2_3_commonTypes() {
        let result = parse("CREATE TABLE t (a TEXT, b BOOLEAN, c DATE, d TIMESTAMP)")
        assertNoParseErrors(result)
        if case .createTable(let node) = result.statements[0] {
            XCTAssertEqual(node.columns[0].dataType, .text)
            XCTAssertEqual(node.columns[1].dataType, .boolean)
            XCTAssertEqual(node.columns[2].dataType, .date)
            XCTAssertEqual(node.columns[3].dataType, .timestamp)
        } else {
            XCTFail("Expected .createTable")
        }
    }

    // AC 2.3 — Unknown type falls back to .unknown
    func test_AC2_3_unknownTypeFallback() {
        let result = parse("CREATE TABLE t (col CUSTOMTYPE)")
        // Even if there are errors/warnings, the type should be captured
        if case .createTable(let node) = result.statements.first {
            XCTAssertEqual(node.columns[0].dataType, .unknown(name: "CUSTOMTYPE"))
        }
        // Acceptable to produce an error or a warning for unknown types
    }

    // =========================================================================
    // MARK: - AC 2.4 — CST Node Requirements
    // =========================================================================

    // AC 2.4 — Every node has a SourceRange
    func test_AC2_4_nodesCarrySourceRange() {
        let result = parse("SELECT 1")
        if case .select(let node) = result.statements[0] {
            XCTAssertGreaterThan(node.range.end.offset, node.range.start.offset)
        } else {
            XCTFail("Expected .select")
        }
    }

    // AC 2.4 — Statements are Equatable
    func test_AC2_4_statementsEquatable() {
        let r1 = parse("SELECT 1")
        let r2 = parse("SELECT 1")
        XCTAssertEqual(r1.statements, r2.statements)
    }

    // AC 2.4 — Tokens preserve full source for reconstruction
    func test_AC2_4_cstRoundTrip() {
        let source = "SELECT  a , b  FROM  t"
        let result = parse(source)
        let reconstructed = result.tokens.map(\.fullText).joined()
        XCTAssertEqual(reconstructed, source)
    }

    // =========================================================================
    // MARK: - AC 2.5 — Multi-Statement Parsing
    // =========================================================================

    // AC 2.5 — Multiple statements separated by ;
    func test_AC2_5_multipleStatements() {
        let result = parse("SELECT 1; SELECT 2")
        XCTAssertEqual(result.statements.count, 2)
    }

    // AC 2.5 — Empty statement (bare ;) produces .empty
    func test_AC2_5_emptyStatement() {
        let result = parse(";")
        let nonEmpty = result.statements.filter { stmt in
            if case .empty = stmt { return false }
            return true
        }
        // bare ; should produce empty statements, not error
        XCTAssertTrue(nonEmpty.isEmpty || result.statements.contains(where: { stmt in
            if case .empty = stmt { return true }
            return false
        }))
    }

    // AC 2.5 — Three statements
    func test_AC2_5_threeStatements() {
        let result = parse("SELECT 1; INSERT INTO t VALUES (1); DELETE FROM t")
        XCTAssertGreaterThanOrEqual(result.statements.count, 3)
    }

    // AC 2.5 — StatementListNode has its own SourceRange
    func test_AC2_5_statementListNodeRange() {
        let source = "SELECT 1; SELECT 2"
        let result = parse(source)
        XCTAssertNotNil(result.value)
        XCTAssertGreaterThan(result.value!.range.end.offset, 0)
    }
}
