# Acceptance Criteria — SQL Parser (Swift)

**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager

## 1. Context

We are building a multi-dialect SQL parser in Swift that produces both lexer tokens and CST nodes. The primary consumers are IDE/editor tooling (syntax highlighting, autocomplete, linting). The parser must be resilient — recovering from errors to produce partial results. Supported dialects: ANSI SQL, MySQL, PostgreSQL, SQLite, SQL Server, Oracle.

> **Terminology note:** This parser produces a **Concrete Syntax Tree (CST)** with trivia-attached tokens, following the swift-syntax model. All references to "AST" in this document should be read as "CST." The tree preserves all tokens including whitespace and comments via the trivia model (AC 1.7). The round-trip guarantee (AC 8.1) depends on this being a full CST.

---

## 2. Lexer / Tokenization

### AC 1.1 — Token Types
The lexer MUST produce tokens of the following categories:
- **Keywords**: All reserved words per dialect (e.g., `SELECT`, `FROM`, `WHERE`, `JOIN`, `CREATE`, `GRANT`, `BEGIN`, `COMMIT`)
- **Identifiers**: Unquoted names (`users`), quoted identifiers (`"column"`, `` `column` ``, `[column]`)
- **Literals**: String (`'hello'`), numeric (`42`, `3.14`, `1.5e10`, `0xFF`, and the money of SQL Server: `$1.50`), boolean (`TRUE`, `FALSE`), null (`NULL`), binary/blob (`X'FF'`, `0xDEAD`), bits (`B'101'`, `0b101`)
- **Operators**: Arithmetic (`+`, `-`, `*`, `/`, `%`), comparison (`=`, `!=`, `<>`, `<`, `>`, `<=`, `>=`), logical (`AND`, `OR`, `NOT`, `IS`, `LIKE`, `IN`, `BETWEEN`, `EXISTS`), bitwise (`&`, `|`, `^`, `~`, `<<`, `>>`), string concatenation (`||`, `+` in SQL Server)
- **Dialect-specific operators** (added from review):
  - `<=>` — MySQL NULL-safe equality operator
  - `~` — PostgreSQL regex match (case-sensitive)
  - `~*` — PostgreSQL regex match (case-insensitive)
  - `!~` — PostgreSQL regex non-match (case-sensitive)
  - `!~*` — PostgreSQL regex non-match (case-insensitive)
  - `@>` — PostgreSQL contains operator (arrays, ranges, JSON)
  - `<@` — PostgreSQL contained-by operator
  - `?` — PostgreSQL JSON existence operator
  - `?|` — PostgreSQL JSON any-existence operator
  - `?&` — PostgreSQL JSON all-existence operator
  - All other signs that stand together in PostgreSQL are one operator, because everybody can define more of them there: `#>>`, `@@`, `<->`, `&&`. A sign (`=-1`), a placeholder (`=?`, `=@name`) or a comment behind an operator is not a part of it
  - `!<`, `!>`, `+=`, `-=`, `*=`, `/=`, `%=`, `&=`, `|=`, `^=` — SQL Server
  - `^=`, `~=` — not equal in Oracle
  - `!` — `NOT` in MySQL
- **Punctuation**: `(`, `)`, `,`, `;`, `.`, `::` (PG cast), `=>` (named parameter), `[` and `]` where they do not enclose a name
- **Comments**: Single-line (`-- ...`), block (`/* ... */`), nested block comments (PostgreSQL). MySQL runs what stands in `/*! ... */` and `/*!50001 ... */`, so there are tokens between the two signs, and only the signs are comments. With a number, this is so in ANSI too. A number that begins with `99` makes it a comment again: no server ever has such a version. MariaDB begins its dumps with `/*!999999 ... */`
- **Separators**: `GO` (SQL Server) and `/` (Oracle) in a line of their own: AC 2.5
- **Whitespace**: Spaces, tabs, newlines — preserved as tokens (required for IDE tooling to reconstruct source)
- **Placeholders/Parameters**: Positional (`?`, `$1`, `?1`, `:1`), named (`:name`, `@name`, `$name`). A colon right behind an operand, or before the name of a function, begins no placeholder: `a[1:n]`, `a[:f(b)]`
- **Unknown/Error**: Any character sequence that cannot be classified

### AC 1.2 — Source Position Tracking
- Every token MUST carry a `SourceRange` containing: start offset, end offset, start line, start column, end line, end column
- All positions use **0-based lines and 0-based columns** counting UTF-8 byte offsets, following the Language Server Protocol (LSP) convention for IDE integration. Ranges are half-open `[start, end)`.
- Positions MUST be accurate to the byte/character for the original input string
- Given a token's `SourceRange`, extracting the substring from the original input MUST produce the token's original text verbatim

### AC 1.3 — Dialect-Aware Keyword Recognition
- The lexer MUST accept a `SqlDialect` parameter (enum: `.ansi`, `.mysql`, `.postgresql`, `.sqlite`, `.sqlServer`, `.oracle`)
- Keywords that are reserved in one dialect but not another MUST be tokenized accordingly (e.g., `LIMIT` is a keyword in MySQL/PG/SQLite but not ANSI)
- An operator with one meaning MUST be recognized in every dialect, because an app does not always know the dialect of a text (`::`, `->`, `<<`, `&&`, `:=`, `==`). Signs that mean something else in another dialect MUST be recognized only in their own (`<=>` in MySQL, `?|` in PostgreSQL)

### AC 1.4 — String and Identifier Quoting
| Dialect    | String Literal | Quoted Identifier | Escape Style          |
|------------|---------------|-------------------|-----------------------|
| ANSI       | `'...'`       | `"..."`           | `''` (double single), `U&'...'` with Unicode codes |
| MySQL      | `'...'` `"..."` (when `ansiQuotes = false`) | `` `...` `` (or `"..."` when `ansiQuotes = true`) | `\'` or `''`, `\\`, `\n` and the others of its manual. `\d` is `d`; `\%` and `\_` keep their backslash |
| PostgreSQL | `'...'`       | `"..."`           | `''`, `E'...'` escape strings, `U&'...'` as in ANSI, `$$...$$` dollar quoting |
| SQLite     | `'...'`       | `"..."` `` `...` `` `[...]` | `''`       |
| SQL Server | `'...'`       | `"..."` `[...]`   | `''`, `]]` in `[...]` |
| Oracle     | `'...'`       | `"..."`           | `''`, `Q'[...]'` alternative quoting |

- The lexer MUST correctly handle each dialect's quoting rules
- `N'...'` is a string literal in every dialect
- `E'...'` MUST read `\b`, `\f`, `\n`, `\r`, `\t`, octal (`\101`), hexadecimal (`\x41`) and Unicode codes (`\u00e9`, `\U0001F600`). A code that is no character MUST produce an error with code `invalidEscapeSequence`, and the text stays as it is written
- `U&'\00e9'` and `U&"\+01F600"` are a text and a name with codes of four or six digits. `\\` is one backslash
- `$$...$$` is a text in ANSI too. So is `$a$...$a$`, if it has an end. Otherwise `$a$` is a parameter, as in SQLite
- Unterminated strings MUST produce an error token with the partial content and position
- **MySQL `ANSI_QUOTES` mode:** MySQL `"..."` behavior depends on the `ANSI_QUOTES` SQL mode. A sub-flag `MySQLDialectOptions.ansiQuotes: Bool = false` controls this. When `false` (default), `"..."` is a string literal. When `true`, `"..."` is an identifier quote. The tokenizer must check this flag.

### AC 1.5 — Numeric Literals
- Integers: `42`, `0`, `99999`
- Decimals: `3.14`, `.5`, `5.`
- Scientific notation: `1.5e10`, `2E-3`
- Hex: `0xFF`, `X'FF'`. In SQL Server, `0x` alone is an empty value
- Bits: `B'101'`, `0b101`. Octal: `0o17`
- Digits in groups: `1_000_000`. In MySQL, `2020_sales` is a name
- The token MUST preserve the original textual representation
- **Note:** Negative numbers like `-7` are parsed as a unary minus operator followed by a positive integer literal. The lexer does NOT produce a single negative integer token. See AC-EDG-004 and AC-LEX-NEW-01.

### AC 1.6 — Comment Handling
- Single-line comments (`--`) MUST consume everything until end-of-line. In MySQL, `--` needs a blank behind it (`5--1` is a subtraction), and `#` begins a comment too
- Block comments (`/* */`) MUST handle nesting in PostgreSQL dialect, non-nesting in others
- Comments MUST be preserved as tokens (IDE tooling needs them)
- Unterminated block comments MUST produce an error token

### AC 1.7 — Whitespace Preservation
- Whitespace tokens MUST be emitted between meaningful tokens
- A "trivia" model is acceptable: whitespace and comments attached to adjacent tokens as leading/trailing trivia, as long as the full source can be reconstructed
- What is there for the program that runs the script, and not for the database, is trivia too: a line such as `\connect shop` (`.command`), and the rows behind `COPY ... FROM stdin` (`.data`). AC 2.5 says which

### AC 1.8 — Streaming / Incremental
- The lexer MUST be usable as a lazy sequence/iterator (no need to tokenize the entire input before the consumer can start reading tokens)
- **Nice to have**: incremental re-lexing — given an edit range, re-lex only the affected portion

### AC-LEX-NEW-01 — Negative Number Tokenization
- `-7` produces TWO tokens: `.minus` at offset 0 and `.integerLiteral("7")` at offset 1. NOT a single literal token.

---

## 3. CST / Parser

### AC 2.1 — Statement Coverage

#### DML (Data Manipulation Language)
- `SELECT` — including `DISTINCT`, `DISTINCT ON (...)` (PG), `ALL`, `TOP` (SQL Server), column aliases (`a AS b`, `a b`, and `b = a` in SQL Server), `*`, qualified `table.*`, and `INTO` with a new table or with variables
- `FROM` — tables, subqueries, table-valued functions, `LATERAL` (PG), `CROSS APPLY`/`OUTER APPLY` (SQL Server), with an alias and names for the columns (`AS t (a, b)`, `AS t (a int, b text)`)
- `JOIN` — `INNER`, `LEFT`/`RIGHT`/`FULL OUTER`, `CROSS`, `NATURAL`, `SELF`, with `ON` or `USING`, and in parentheses. In `a JOIN b JOIN c ON x ON y`, the second condition belongs to the first join
- A comma between tables is a `CROSS JOIN`. It binds less than a join, so `a, b JOIN c ON x` joins `a` with `b JOIN c`. Only in SQLite both go from left to right. A comma before a join (`a, LEFT JOIN b ON x`) is an error, and the join goes on with `a`
- Hints to the optimizer are read, but are not in the tree: `WITH (NOLOCK)`, `USE INDEX (a)`, `INDEXED BY a`, `INNER HASH JOIN`, `SQL_NO_CACHE`, `OPTION (RECOMPILE)`, `AS MATERIALIZED (...)`, and `ONLY` in front of a table (ANSI, PG)
- `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY` (with `ASC`/`DESC`/`NULLS FIRST`/`NULLS LAST`)
- `LIMIT`/`OFFSET` (MySQL, PG, SQLite) in any order, `LIMIT 5, 10` with the offset first, `FETCH FIRST ... ROWS ONLY` (ANSI, Oracle, SQL Server), `TOP`. All of them give the same `limit` and `offset`; `PERCENT` and `WITH TIES` give a flag each
- `UNION`, `INTERSECT`, `EXCEPT`, `MINUS` (with `ALL`/`DISTINCT`). The operations of a chain are in the order of the text, also where `INTERSECT` binds more. Each part can stand in parentheses: `(SELECT a ORDER BY b LIMIT 1) UNION (SELECT c)`. An order, a limit or a lock (AC 2.7) without them belongs to the whole chain, so before a `UNION` it is an error. In the tree, it is at the last query
- `VALUES (1, 2), (3, 4)` is a query: as a statement, in `FROM`, in `WITH` and in a chain. In MySQL it is `VALUES ROW(1, 2)`, because `VALUES(a)` is a function there
- `INSERT INTO ...` with `VALUES`, a query, `DEFAULT VALUES`, or `EXEC` (SQL Server). `INSERT INTO a SET b = 1` (MySQL) gives the same tree as `INSERT INTO a (b) VALUES (1)`. MySQL and SQL Server need no `INTO`
- What to do with a row that is there already: `ON CONFLICT (a) DO UPDATE SET ...` or `DO NOTHING` (PostgreSQL, SQLite) and `ON DUPLICATE KEY UPDATE ...` (MySQL) are the `conflicts` of the `InsertNode`. `INSERT OR IGNORE`, `UPDATE OR REPLACE` (SQLite) and `INSERT IGNORE` (MySQL) are the `orAction` of the node. `REPLACE INTO` is the same as `INSERT OR REPLACE INTO`
- `UPDATE ... SET ... WHERE`, with other tables behind `FROM` (PostgreSQL, SQL Server, SQLite), or joined before the `SET` (MySQL). `(a, b) = (SELECT 1, 2)` is one `SetClause` with two columns. SQL Server also has `a += 1`
- `DELETE FROM ... WHERE`, with other tables behind `USING` (PostgreSQL, MySQL) or behind a second `FROM` (`DELETE a FROM b`: SQL Server, MySQL), and with more than one table to delete from (MySQL), which needs the `USING`, or a `FROM` behind these tables: `DELETE FROM a, b USING c`, `DELETE a, b FROM c`. SQL Server and Oracle need no `FROM`
- An order and a limit behind `UPDATE` and `DELETE` (MySQL, SQLite), and `TOP` (SQL Server)
- What a change gives back is a `ReturningClauseNode`: `RETURNING a AS b` (PostgreSQL, SQLite, MariaDB), `RETURNING a INTO :b` (Oracle), `OUTPUT inserted.a INTO b (c)` (SQL Server)
- `MERGE` — a table as in `FROM`, and `WHEN MATCHED`, `WHEN NOT MATCHED`, `WHEN NOT MATCHED BY SOURCE`, each with a condition (`AND ...`, or in Oracle a `WHERE` behind the action) and with `UPDATE`, `INSERT`, `DELETE` or `DO NOTHING`. In Oracle, `DELETE WHERE ...` can follow the `UPDATE`
- `WITH` (Common Table Expressions) — including recursive CTEs, before each query, also one in parentheses, and before `INSERT`, `UPDATE`, `DELETE` and `MERGE`. In the place of a query, PostgreSQL allows a change that returns something: `WITH a AS (DELETE FROM b RETURNING *)`
- `TRUNCATE TABLE` — All dialects. Resets table data without logging individual row deletions. Produces `TruncateTableNode`.
- `CALL a(1)` — All dialects. Produces a `CallNode`. So does `EXEC a 1, @b = 2, @c OUTPUT` (SQL Server), `EXEC a(1)` (SQL*Plus), and `EXECUTE` of a prepared statement: `EXECUTE a USING @b` (MySQL), `EXECUTE a(1)` (PostgreSQL). What gets the result is its `into`: `EXEC @a = b` (SQL Server), `CALL b() INTO :a` (Oracle). At the beginning of a batch of SQL Server, a procedure whose name begins with `sp_` or `xp_` needs no `EXEC`

#### DDL (Data Definition Language)
- `CREATE TABLE` — columns, data types, constraints (`PRIMARY KEY`, `FOREIGN KEY`, `UNIQUE`, `NOT NULL`, `CHECK`, `DEFAULT`), `IF NOT EXISTS`, `TEMPORARY`, the tables whose columns it has too (`LIKE a`, `INHERITS (a)`, `PARTITION OF a`), and a query: `AS SELECT ...`, in MySQL also without the `AS`
- A column also has a `COLLATE`, a `COMMENT` (MySQL) and a value that is computed from others: `GENERATED ALWAYS AS (a + b)`, `AS (a + b)`, in SQL Server also `AS a + b`. `AUTO_INCREMENT` (MySQL), `AUTOINCREMENT` (SQLite), `IDENTITY(1, 1)` (SQL Server) and `GENERATED ... AS IDENTITY` are the same constraint. `REFERENCES` has what happens `ON DELETE` and `ON UPDATE`
- A key that is no constraint is an `.index` of the table: `KEY a (b)` and `FULLTEXT KEY (b)` (MySQL), `INDEX a (b)` (MySQL, SQL Server). But `key TEXT` is a column. In the columns of a key, `b(10)` and `b DESC` are the column `b`, and an expression is its text
- What the tree has no place for is left out without a message: the names of constraints, how and where the data is stored (`ENGINE=InnoDB`, `TABLESPACE a`, `PARTITION BY ...`, `WITH (...)`, `CLUSTERED`), and words such as `DEFERRABLE`, `ENABLE`, `NO INHERIT` and `ON UPDATE CURRENT_TIMESTAMP`
- `ALTER TABLE` — `ADD COLUMN`, `ADD CONSTRAINT`, `DROP COLUMN`, `DROP CONSTRAINT`, `RENAME`, `MODIFY`/`ALTER COLUMN`. Any other change is its text: `OWNER TO a`. `CHANGE a b INT` (MySQL) is a `RENAME` and a `MODIFY`, `ADD a INT, b INT` (SQL Server) and `ADD (a INT, b INT)` (Oracle) are two `ADD`. A changed column has only what the change says: in `ALTER COLUMN a SET NOT NULL`, its type is unknown and has no name
- `DROP TABLE` — `IF EXISTS`, `CASCADE`/`RESTRICT`, and more than one table. This is so for views, indexes and schemas too
- `CREATE`/`DROP VIEW`, also `MATERIALIZED` and `TEMPORARY` ones
- `CREATE`/`DROP INDEX` — what it sorts by, with expressions and their order, the kind of index (`USING gin`, `FULLTEXT`), the columns that it only carries along (`INCLUDE`), and its `WHERE`
- `CREATE`/`DROP SCHEMA`/`DATABASE`
- `CREATE TRIGGER`, `FUNCTION` and `PROCEDURE` — the name, and the tokens of the rest, which is not read. A program ends with its batch (AC 2.5). Without a separator behind it, it ends with the first `;` that does not stand between `BEGIN` and `END`, but in SQL Server with the text

#### DCL (Data Control Language)
- `GRANT ... ON ... TO ...` — any number of privileges, with their columns (`UPDATE (a, b)`), of things they are for, and of users. A role is a privilege too: `GRANT admin TO joe`. The kind of the things stands before their names: `SCHEMA a, b`, `ALL TABLES IN SCHEMA a`, `OBJECT::a` (SQL Server). `WITH GRANT OPTION` is a flag
- `REVOKE ... ON ... FROM ...` — also `GRANT OPTION FOR ...` and `CASCADE`
- `DENY` (SQL Server)
- What else can follow the users is read, but is not in the tree: `IDENTIFIED BY 'a'`, `GRANTED BY a`, `AS a`

#### TCL (Transaction Control Language)
- `BEGIN` / `START TRANSACTION`
- `COMMIT`, or `END` (PostgreSQL, SQLite)
- `ROLLBACK`, or `ABORT` (PostgreSQL), and `ROLLBACK TO a`
- `SAVEPOINT` / `RELEASE SAVEPOINT`, and `SAVE TRANSACTION` (SQL Server)
- `SET TRANSACTION ISOLATION LEVEL READ COMMITTED` — A `SET` like those below. Its value is all the text behind `TRANSACTION`
- What can follow these words is read, but is not in the tree: `ISOLATION LEVEL SERIALIZABLE, READ ONLY`, `IMMEDIATE`, `AND NO CHAIN`, the name of a transaction

#### Utility
- `EXPLAIN` / `EXPLAIN ANALYZE` — of each statement that can be parsed, with options: `(ANALYZE, COSTS OFF)` (PostgreSQL), `FORMAT=JSON` (MySQL), `QUERY PLAN` (SQLite), `PLAN SET ... FOR` (Oracle). In MySQL, `DESCRIBE SELECT 1` is an `EXPLAIN`, and `EXPLAIN a` is a `DESCRIBE`
- `USE` (MySQL, SQL Server)
- `SET` — variables and settings, with or without a sign: `@a = 1`, `@a := 1` (MySQL), `@a += 1` (SQL Server), `a TO b, c` (PostgreSQL), `NOCOUNT ON` (SQL Server), `NAMES utf8`, `TIME ZONE 'UTC'`. A list is a row. More than one setting can follow: `SET a = 1, GLOBAL b = 2` (MySQL), `SET a, b ON` (SQL Server). A value that is no expression is its text
- `SHOW` — what is shown, and the rest of the text: `SHOW FULL COLUMNS FROM a` (MySQL), `SHOW search_path` (PostgreSQL), `SHOW ERRORS` (SQL*Plus)
- `DESCRIBE` / `DESC` — a table, in MySQL also with a column or with a pattern for the names of columns
- `VACUUM` (SQLite, PG) — with options, tables, and `INTO 'a'`
- `PRAGMA` (SQLite)
- `EXECUTE IMMEDIATE`, and `EXEC ('SELECT ' + @a)` (SQL Server) — Parsed as a distinct statement node at top level. Produces `ExecuteImmediateNode` with fields `dynamicSql: Expression`, `intoVariables: [Expression]?`, `usingArguments: [Expression]?`. Inside `BEGIN...END` blocks, `EXECUTE IMMEDIATE` is handled as raw tokens per the `RawBodyNode` rules.

#### Statements Without a Node

These statements give no error. The tree has each of them as its tokens (`.raw`):

- `CREATE`, `ALTER` and `DROP` of all that is not named above: `SEQUENCE`, `TYPE`, `DOMAIN`, `EXTENSION`, `ROLE`, `USER`, `POLICY`, `EVENT`, `PACKAGE`, `SYNONYM` and others. This is so for `ALTER VIEW`, `ALTER INDEX`, `ALTER PROCEDURE` and `DROP PROCEDURE` too
- `COMMENT ON`, `COPY`, `LOCK`, `ANALYZE`, `PREPARE`, `DECLARE`, `FETCH`, `REFRESH MATERIALIZED VIEW`, `REINDEX` (PostgreSQL), `LOAD DATA`, `RENAME TABLE`, `FLUSH`, `OPTIMIZE` (MySQL), `ATTACH`, `DETACH` (SQLite), `AUDIT`, `PURGE` (Oracle), `BACKUP`, `DBCC`, `BULK INSERT` (SQL Server) and others
- A block of Oracle: `DECLARE ... BEGIN ... END;` is one statement
- In SQL Server, `DECLARE`, `PRINT`, `RAISERROR`, `THROW`, `RETURN`, `GOTO`, `name:`, and each part of the control flow: `IF a = 1`, `ELSE`, `WHILE a = 1`, `BEGIN`, `END`, `BEGIN TRY`. What stands between these is read, and is in the list as all other statements: `IF @a = 1 SELECT 2` has two. In a script of ANSI this is so too

> **Locking clauses (`FOR UPDATE` / `FOR SHARE` / `FOR NO KEY UPDATE` / `FOR KEY SHARE`)** are the `locks` of a query: AC 2.7. Behind an `UPDATE` or a `DELETE` they give an `ErrorNode`.

### AC 2.2 — Expression Parsing
- Binary expressions: arithmetic, comparison, logical, string concat, with correct precedence and associativity
- Unary expressions: `-`, `+`, `NOT`, `~`; `PRIOR` and `CONNECT_BY_ROOT` (Oracle), `BINARY` (MySQL)
- Parenthesized expressions
- `*` is a whole column or a whole argument, and no part of an expression: `a * * b` gives an error
- Function calls: `func(arg1, arg2)`, `func(DISTINCT x)`, `func(*)`, arguments with a name (`func(a => 1)`; nowhere else is `=>` an operator), a query (`func((SELECT ...), 1)`). Only `ALL`, `ANY`, `SOME`, `ARRAY`, `CURSOR`, `JSON_ARRAY`, `MULTISET`, `TABLE`, `THE` and `UNIQUE` can have one without parentheses of its own (`ANY (SELECT ...)`)
- Aggregate functions: `COUNT`, `SUM`, `AVG`, `MIN`, `MAX`, `GROUP_CONCAT`/`STRING_AGG`/`LISTAGG`, with `ORDER BY` and `SEPARATOR` in the parentheses, and with `WITHIN GROUP (ORDER BY ...)` and `FILTER (WHERE ...)` behind them
- Window functions: `func() OVER (PARTITION BY ... ORDER BY ... frame_clause)`, `func() OVER name` with the windows of the `WINDOW` clause, `IGNORE NULLS`. A frame has `ROWS`, `RANGE` or `GROUPS`, one or two bounds, and `EXCLUDE`
- `CASE WHEN ... THEN ... ELSE ... END`
- `CAST(expr AS type)`, `expr::type` (PG), a type before a text (`DATE '2020-01-01'`)
- `IN (list)`, `IN (subquery)`, `IN name` (SQLite). A list can be empty
- `BETWEEN ... AND ...`
- `LIKE`, `ILIKE` and `SIMILAR TO` (PG), `GLOB` and `MATCH` (SQLite), `REGEXP` and `RLIKE` (MySQL), with `ESCAPE`; `MATCH (...) AGAINST (...)` (MySQL)
- `IS NULL`, `IS NOT NULL`, `IS TRUE`, `IS DISTINCT FROM`; `ISNULL` and `NOTNULL` (PostgreSQL, SQLite, ANSI). What follows `IS NULL` or `IS TRUE` belongs to the whole test: `a IS TRUE = b` is `(a IS TRUE) = b`. In SQLite, `TRUE` is an operand as any other
- `EXISTS (subquery)`
- Scalar subqueries `(SELECT ...)`
- Array subscript `arr[1]` and slice `arr[1:2]` (PG), a part of a value: `(expr).name`
- JSON operators: `->`, `->>`, `#>`, `#>>` (PG), `->`, `->>` (MySQL 5.7+)
- Type constructors: `ARRAY[...]`, `ROW(...)` and `(a, b)`, `INTERVAL '1 day'`, `INTERVAL '1' DAY`, `INTERVAL a + 1 DAY` (MySQL)
- Words between the arguments of a function, each a unary expression with the word as its operator: `EXTRACT(YEAR FROM a)`, `SUBSTRING(a FROM 1 FOR 2)`, `TRIM(BOTH 'x' FROM a)`, `CONVERT(a USING utf8mb4)`
- `COLLATE name`, `AT TIME ZONE expr`, `NEXT VALUE FOR name`, `a OPERATOR(public.=) b` (PG)
- Two texts in a row are one text: always in MySQL, and if the second one is on a new line in ANSI, PostgreSQL and Oracle

A word that is an operator, a function or a type in one place can be a name in another. It is a name if what follows does not go with it: `interval`, `date`, `array`, `match`, `mod`, `filter`, `over`, `binary`, `prior`.

**The order of the operators**, from those that bind least:

| Dialects | Order |
|---|---|
| All | `:=` `+=`, then `OR`, `XOR`, `AND`, `NOT`, `IS`, comparisons (`=` `<` `<>`), tests (`IN` `BETWEEN` `LIKE` and the like), the operators below, `AT TIME ZONE`, `COLLATE`, a sign (`-a`), `::` and `[1]` |
| ANSI, Oracle | bits, then `+` `-` <code>&#124;&#124;</code>, then `*` `/` `%` |
| PostgreSQL | <code>&#124;&#124;</code>, `->`, bits, `~` and all operators of its own, then `+` `-`, then `*` `/` `%`, then `^` (a power) |
| MySQL | <code>&#124;</code>, then `&`, then `<<` `>>`, then `+` `-`, then `*` `/` `%` `DIV` `MOD`, then `^`, then `->`. <code>&#124;&#124;</code> is `OR`, and `&&` is `AND` |
| SQLite | bits, then `+` `-`, then `*` `/` `%`, then <code>&#124;&#124;</code> `->`. The tests, `IS`, `=` and `<>` are at one level, below `<` |
| SQL Server | `+` `-` and bits, then `*` `/` `%`. A sign stands with these: `-a * b` is `-(a * b)` |

In every dialect, `&&` is `AND` (but not in PostgreSQL), and `==` is `=`.

**Expression Precedence:** Operator precedence is resolved DURING parsing (not deferred). The parser uses a Pratt parsing / precedence climbing algorithm for expressions. The resulting CST encodes precedence via tree structure — higher-precedence operations are deeper in the tree. The Pratt parser uses an explicit precedence table, NOT recursive descent per precedence level, avoiding deep call stacks.

### AC 2.3 — Data Types
- The parser MUST recognize common SQL data types and produce typed CST nodes:
  - Numeric: `INT`, `INTEGER`, `BIGINT`, `SMALLINT`, `TINYINT`, `DECIMAL(p,s)`, `NUMERIC(p,s)`, `FLOAT`, `DOUBLE`, `REAL`
  - String: `CHAR(n)`, `VARCHAR(n)`, `TEXT`, `NCHAR`, `NVARCHAR`, `CLOB`
  - Date/Time: `DATE`, `TIME`, `TIMESTAMP`, `DATETIME`, `INTERVAL`
  - Binary: `BLOB`, `BINARY`, `VARBINARY`, `BYTEA` (PG)
  - Boolean: `BOOLEAN`, `BOOL`
  - JSON: `JSON`, `JSONB` (PG)
  - Dialect-specific: `SERIAL`/`BIGSERIAL` (PG), `AUTO_INCREMENT` (MySQL), `IDENTITY` (SQL Server), `UUID`, `ENUM`, `ARRAY`, `ROWID` (Oracle)

```swift
/// For SQLite's permissive type affinity system and other unrecognized types
public enum DataType: Sendable, Equatable {
    // ... standard types (INT, VARCHAR, etc.) ...
    case unknown(name: String) // Fallback for unrecognized type names (e.g., SQLite "BLOB SUB_TYPE TEXT")
}
```

- A type can have more than one word, an array, and a list of values. If it is not exactly one of the types above, it is unknown and has its text in capital letters: `INT UNSIGNED`, `TEXT[]`, `NVARCHAR(MAX)`, `TIMESTAMP WITH TIME ZONE`, `ENUM('a','b')`. In SQLite, all words up to the first constraint belong to the type
- `CHARACTER VARYING(5)` is `.varchar`, and `TIMESTAMP WITHOUT TIME ZONE` is `.timestamp`. In SQL Server, the quotes in `[int]` say nothing

### AC 2.4 — CST Node Requirements
- Every CST node MUST carry a `SourceRange` mapping back to the original source
- Every CST node MUST be representable as a Swift `enum` or `struct` with associated values
- The CST MUST be a concrete syntax tree — preserving all tokens including whitespace and comments — so the original source can be perfectly reconstructed from the tree
- The CST MUST support the Visitor pattern for traversal
- The CST MUST be equatable (for testing) and printable (for debugging)

### AC 2.5 — Multi-Statement Parsing
- The parser MUST handle multiple SQL statements separated by `;`
- Each statement produces its own CST node within a top-level `StatementListNode` CST root node (not a plain Swift array). `ParseResult.statements` returns the children of this node as `[Statement]` for convenience, but the CST root is `StatementListNode` with its own `SourceRange`.
- Empty statements (bare `;`) MUST be handled gracefully (producing `EmptyStatementNode`)
- `GO` (SQL Server, also `GO 5`) and `/` (Oracle) end a statement and a batch if they stand in a line of their own. `ParseResult.batches` has the statements of each batch. A program goes on to the end of its batch, also over a `;`
- ANSI has both separators. There, the `/` is a division if something follows that begins no statement
- Behind `DELIMITER //` (MySQL), a statement ends with `//`, and a program can have a `;`. `DELIMITER ;` ends this
- A line for the program that runs the script is no statement:
  - psql: each line with a backslash (`\connect a`), also behind a statement. `\g`, `\gexec` and the like end a statement as a `;` does, and so does `\G` in MySQL
  - sqlite3: `.mode csv`
  - sqlcmd: `:setvar a b`, `:r a.sql`, `:on error exit`
  - mysql: `source a.sql`
  - SQL*Plus: `@a.sql`, `PROMPT`, `SPOOL`, `REM`, `EXIT`, `WHENEVER` and others. `SET ECHO OFF`, `SHOW ERRORS`, `DESC a` and `EXEC a` are statements that need no `;`: behind them, the next line can begin with any statement
- Such a line counts only where a statement can begin. In the middle of one, `prompt` and `rem` are names. ANSI knows the lines of all these programs
- The rows between `COPY a FROM stdin;` and `\.` (PostgreSQL) are no statements
- An expression alone (AC 5.2) is no script, so it has no separators and no such lines

### AC 2.6 — Names
- A name is a word, or any text in quotes. The tree has it as it is written, but without the quotes: `SELECT Date FROM "My Data"` has the names `Date` and `My Data`. This is so in every dialect, also for a word that is a keyword in some of them
- Only the names of functions that do not stand in quotes, privileges, and words that say more about a statement (`SHOW TABLES`, `EXPLAIN VERBOSE`, `SET GLOBAL a`) are in capital letters
- A name can have any number of parts: `db.schema.table`. The tree has them as one text with dots between. A part that has a dot itself stays in quotes (`"a.b".c`), so there is one way to read each name. In an expression, `a.b.c` is `.qualifiedIdentifier("a.b", "c")`
- These words are names only in quotes: `SELECT`, `FROM`, `WHERE`, `GROUP`, `HAVING`, `ORDER`, `UNION`, `INTERSECT`, `EXCEPT`, `ON`, `AS`, `AND`, `OR`, `IN`, `IS`, `LIKE`, `BETWEEN`, `WHEN`, `THEN`, `ELSE`, `INTO`, `JOIN`, `USING`, `CREATE`, `DROP`, `ALTER`, `INSERT`, `UPDATE`, `DELETE`, `ALL`, `DISTINCT`, `NOT`, `NULL`. Behind a dot or `AS`, and in a list of columns, every word is a name. In SQLite, `like` is one wherever a name or a value is expected: `CREATE TABLE a (like INT)`, `like('a%', b)`. Only PostgreSQL has a table `SET` in `UPDATE set ...` or `VALUES` in `INSERT INTO values ...`; in the other dialects, the name is missing there
- An alias without `AS` cannot be a word that goes on with the query (`LIMIT`, `LEFT`), or a word that begins a statement if it is the first one in its line. In SQL Server, it cannot be a reserved word that begins one (`EXEC`, `MERGE`, `GRANT`) anywhere
- Many words that begin a statement are names if what follows does not go with that: `SELECT open, close FROM lock`
- Where nothing but a name can stand, a text in quotes is one: `FROM 'users'`. As an alias (`a AS 'x'`) it gives an error in Oracle and PostgreSQL
- In the place of a table there can also be a variable (`@rows`, SQL Server) or a parameter (`:rows`). The name of a table can lie in another database (`users@remote`, Oracle)
- Some words have a meaning in one dialect only: `PRIOR` and `CONNECT_BY_ROOT` before a value (Oracle), `BINARY` before a value, `HIGH_PRIORITY` and `SQL_CACHE` behind `SELECT` (MySQL), and `(NOLOCK)` (SQL Server). In ANSI they have it too. In the others they are names

### AC 2.7 — Locking Clauses
- What locks the rows that a query finds is in the `locks` of its `SelectNode`, in the order of the text. Each `SqlRowLock` has a strength (`FOR UPDATE`, `FOR NO KEY UPDATE`, `FOR SHARE`, `FOR KEY SHARE`), the names behind `OF`, and what to do with rows that are locked already (`NOWAIT`, `SKIP LOCKED`, `WAIT 5`). `LOCK IN SHARE MODE` is the same as `FOR SHARE`. The `locks` of a query that locks nothing are nil, and are not in its JSON
- Every dialect reads all of them, as it does with a `LIMIT`. This is what the databases know:

| Database | Clauses |
|---|---|
| PostgreSQL | All four with `OF table, ...` and `NOWAIT` or `SKIP LOCKED`, more than one in a row, before or behind the limit |
| MySQL | `FOR UPDATE` and `FOR SHARE` with the same endings, and `LOCK IN SHARE MODE`, before or behind an `INTO`. In MariaDB, `FOR UPDATE` and `LOCK IN SHARE MODE` with `NOWAIT`, `SKIP LOCKED` or `WAIT 5` |
| Oracle | `FOR UPDATE` with `OF column, ...` and `NOWAIT`, `SKIP LOCKED`, `WAIT 5` or `WAIT 5 MILLISECONDS` |
| ANSI, SQL Server | `FOR UPDATE OF column, ...` in a `DECLARE CURSOR` only. That statement has no node: AC 2.1 |
| SQLite | None |

- A query in parentheses, in `FROM`, in `WITH`, behind `INSERT INTO a`, `CREATE TABLE a AS`, `CREATE VIEW a AS` or `EXPLAIN` can have locks too. Behind a chain, a lock belongs to the whole of it and is at the last query, as an order is
- `FOR XML`, `FOR JSON`, the `FOR` between arguments (`SUBSTRING((SELECT a) FOR share)`), `ON DUPLICATE KEY UPDATE`, and the `FOR UPDATE` of a policy or a trigger are no locks
- The words of a lock are names wherever they were: `SELECT a share FROM t lock`. Only what begins a lock is no alias without an `AS`: `FROM t FOR UPDATE`, `FROM t LOCK IN SHARE MODE`. Behind `OF`, `nowait` is a name too, but not in Oracle, which reserves it
- A mistake gives one message and leaves the lock in the tree: a word that is missing (`FOR NO UPDATE`), `OF` without a name, more than one of `NOWAIT`, `WAIT` and `SKIP LOCKED` (the first one counts). `FOR` with nothing behind it is left out. The messages say what the dialect knows: `'UPDATE' or 'SHARE'`, but in Oracle only `'UPDATE'`, and in SQL Server `'XML' or 'JSON'`

---

## 4. Error Recovery

### AC 3.1 — Resilient Parsing
- Given invalid SQL input, the parser MUST NOT crash or throw an unrecoverable error
- The parser MUST produce a partial CST containing all successfully parsed nodes
- Unparseable regions MUST be represented as `ErrorNode` CST nodes containing the raw tokens
- A missing word or sign MUST NOT hide the rest of its statement. The parser goes on as if it were there. What does not fit in parentheses is left out, up to the `)`
- In the columns of a table, what does not fit is left out only up to the next comma. If the comma is missing, the next column is read too: one that begins a line, or has a type of AC 2.3. SQLite needs no comma between the constraints of a table
- In what the tree has as text, or not at all, only the parentheses are checked: `WITH (a = 1` gives an error. The bodies of programs are not checked
- A name of two words needs quotes. In `CREATE TABLE my table (a INT)` the second word is an error and is left out. The same goes for a sign or a number there, and for a view and an index
- `IF NOT EXISTS` behind the name of a new table, view, index or schema is an error, and means the same as before it. What can follow the name or the columns begins with a word, so a sign there is an error: `CREATE DATABASE my-db`, `CREATE TABLE a (b INT), c INT`
- The parser MUST continue parsing after encountering an error (statement-level recovery at minimum — skip to next `;` or keyword boundary)

**Statement Boundary Keywords for Error Recovery (panic-mode recovery sync points):**
Each word that a statement of AC 2.1 can begin with, `;`, the separators of AC 2.5, and EOF. Such a word begins no statement behind a comma, or behind a word that goes with it: `ON DELETE`, `FOR UPDATE`, `FOR NO KEY UPDATE`, `UNION ALL SELECT`. (In T-SQL, a line can end with `SET a ON`, so a statement can begin in the next one.) `CALL`, `DESC`, `EXEC`, `EXECUTE`, `RELEASE`, `SET`, `SHOW`, `START`, `USE` and `WITH` often stand inside of other statements. They begin one only at the beginning of a line. Behind a complete statement, this is so for `DESC`, `START` and `WITH` only: `SELECT 1 EXEC a` has two statements. `SET NULL`, `SET NOT NULL`, `SET DEFAULT 1` and `SET (a = 1)` never begin one.

T-SQL needs no `;`, so its statements can follow each other in one line, in ANSI too: `PRINT 'a' SET @b = 1`, `SELECT 1 (SELECT 2)`. Behind one of them, `EXEC`, `EXECUTE`, `SET` and `USE` begin a statement in the middle of a line too, but not the `SET b = 1` of an `UPDATE`, the right `EXECUTE ON a`, and `(EXECUTE AS a)`. All other statements without a node go on to a `;`, or to a line that begins with such a word.

The first `SET` behind an `ALTER` belongs to it. In T-SQL, `SET a ON` does only behind the name of a database or `CONFIGURATION`, and in `ALTER FULLTEXT INDEX`, and `SET @a = 1` never does. `FETCH NEXT FROM a` is a statement of T-SQL, and no limit of the query before it.

**ErrorNode Granularity:**

```swift
/// An ErrorNode has what means nothing to the parser:
/// - A statement that cannot be read: all of its tokens
/// - Something behind a complete statement: the tokens from there on
/// Both end at the next statement boundary. An ErrorNode NEVER spans multiple statements.
/// A part that is missing inside of a statement needs none: the tree has an empty name in its place, with a
/// zero-width range right behind the token before it. So each node lies inside of the one around it.
public struct ErrorNode: Sendable, Equatable {
    public let rawTokens: [Token]       // The tokens consumed by this error
    public let range: SourceRange
    public let expectedKinds: [String]  // What can stand there (for IDE completion). Empty if the statement is known
    public let diagnostic: Diagnostic
}
```

### AC 3.2 — Diagnostic Messages
- Each error MUST produce a `Diagnostic` containing:
  - Severity: `error`, `warning`, `info`
  - `SourceRange` pointing to the problematic token(s)
  - Human-readable message (e.g., "Expected `)` to close function arguments")
  - Error code: a non-nil `code` field set to the `rawValue` of a `SqlDiagnosticCode` case. Note: `Diagnostic.code` is `String?` (from ParserCore); the SQL parser guarantees it is always non-nil and matches a `SqlDiagnosticCode` raw value for programmatic handling.
- The parser MUST be able to return multiple diagnostics per input (not just the first error)
- One mistake MUST give one error, at the token that does not fit: "Expected an expression before 'FROM'", "Expected ')' before 'b'", "Expected a name behind 'a.'", "Unexpected 'FORM'", "Unexpected end of the text"
- Every diagnostic produced by the SQL parser has a non-nil `code` field set to one of the `SqlDiagnosticCode` string raw values.

#### SqlDiagnosticCode

| Code | Severity | Triggered By | Description |
|------|----------|-------------|-------------|
| `unexpectedToken` | error | AC 3.1 | Token not expected in current context |
| `missingToken` | error | AC 3.1 | Expected token not found (e.g., missing closing paren) |
| `unterminatedString` | error | AC 1.4 | String literal not closed |
| `unterminatedComment` | error | AC 1.6 | Block comment `/* */` not closed |
| `unterminatedQuotedIdentifier` | error | AC 1.4 | Quoted identifier not closed |
| `invalidEscapeSequence` | error | AC 1.4 | Escape in a string literal that is no character |
| `invalidNumericLiteral` | error | AC 1.5 | Malformed number |
| `dialectNotSupported` | warning | AC 4.1 | Syntax valid in another dialect but not the active one |
| `deprecatedSyntax` | warning | RQ-8 | Deprecated syntax (e.g., Oracle `(+)` outer join syntax, SQL Server `!<`/`!>` operators). Each warning includes the deprecated token's `SourceRange` and a suggested replacement in the message text. Consumers can suppress specific warning codes programmatically. |
| `nullComparisonWarning` | warning | AC-EDG-010 | `= NULL` instead of `IS NULL`, `<> NULL` instead of `IS NOT NULL` |
| `implicitCrossJoin` | info | AC 3.2 | Comma-separated FROM tables, at the comma. Not before a function or `LATERAL`, which can use the table before it |
| `incompleteInput` | info | AC 3.3 | Input appears truncated / expecting more |
| `duplicateColumn` | warning | - | Duplicate column in SELECT list |
| `ambiguousColumnReference` | warning | - | Column name exists in multiple tables |
| `unknownDialectFeature` | info | AC 4.1 | Unrecognized dialect-specific syntax |
| `depthLimitExceeded` | error | AC 6.2, AC-EDG-007 | Nesting too deep to parse |

### AC 3.3 — Incomplete Input
- For IDE use: partial statements (e.g., `SELECT * FROM |` where `|` is cursor) MUST produce a partial CST, not just an error
- The parser SHOULD indicate "expecting more input" vs "definitely invalid"

---

## 5. Dialect Handling

### AC 4.1 — Dialect Configuration
- The parser MUST accept a `SqlDialect` enum at initialization
- Dialect choice affects: keyword set, quoting rules, operator recognition, syntax variants, data type names
- Dialect change is allowed ONLY before the first call to `parse()` or `tokenize()`. Once tokenization has begun, the dialect is locked. "Without re-instantiation" means the parser object's `.dialect` property can be mutated between parse calls, not mid-parse.

### AC 4.2 — Dialect-Specific Syntax Examples
- **MySQL**: `` `backtick` `` identifiers, `LIMIT ... OFFSET`, `LIMIT 5, 10`, `INSERT ... ON DUPLICATE KEY UPDATE`, `GROUP_CONCAT`, `SHOW TABLES`, `USE database`, `XOR`, `DIV`, `REGEXP`, `MATCH ... AGAINST`, `@a := 1`, `_utf8mb4'text'`, `LOCK IN SHARE MODE`, `DELIMITER`, `/*!50001 ... */`, users with a host (`'a'@'localhost'`)
- **PostgreSQL**: `DISTINCT ON (a)`, `SELECT` without a column (`EXISTS (SELECT FROM t)`), `::` casting, `$$` dollar quoting, `RETURNING`, `ON CONFLICT DO`, `ILIKE`, `SIMILAR TO`, array syntax `'{1,2,3}'`, `ARRAY[1,2,3]`, nested block comments, `E'escape\nstring'`, `FOR NO KEY UPDATE`, `FOR KEY SHARE`, `COPY ... FROM stdin` with its rows
- **SQLite**: `PRAGMA`, loose typing, `INSERT OR REPLACE`, `VACUUM`, `ATTACH`/`DETACH`, `[bracket]` identifiers
- **SQL Server**: `[bracket]` identifiers, `TOP n`, `SELECT Total = SUM(a)`, `FOR XML`/`FOR JSON` behind a query (its `format`, as a text), `CROSS APPLY`/`OUTER APPLY`, `MERGE`, `DENY`, `@@variables`, `+` for string concat, `IDENTITY`, `GO` batch separator, `IF`, `WHILE`, `BEGIN ... END` and `TRY ... CATCH` outside of a program, `EXEC @a = b @c = 1, @d OUTPUT`. `OFFSET N ROWS FETCH NEXT M ROWS ONLY` — `FETCH` cannot appear without a preceding `OFFSET`; the parser enforces this in SQL Server dialect mode and emits an error if `FETCH` appears without `OFFSET`.
- **Oracle**: `ROWNUM`, `CONNECT BY`/`START WITH` in any order, `ORDER SIBLINGS BY`, `SELECT UNIQUE`, `Q'[...]'` quoting, `DUAL`, `MINUS` (instead of `EXCEPT`), `NVL`, sequences with `NEXTVAL`/`CURRVAL`, `FOR UPDATE OF a WAIT 5`, blocks (`DECLARE ... BEGIN ... END;`) with a `/` behind them. The `(+)` outer join syntax is deprecated — the parser accepts it but emits a `SqlDiagnosticCode.deprecatedSyntax` warning with `.warning` severity suggesting ANSI `LEFT OUTER JOIN`.

---

## 6. Swift API Design

### AC 5.1 — Public Types
- `Token` — struct with: `kind` (enum), `text` (String), `range` (SourceRange), optional `trivia` (leading/trailing whitespace and comments)
- `TokenKind` — enum covering all token categories from AC 1.1
- `Statement` — enum with cases for each statement type
- `Expression` — enum with cases for each expression type
- `SourceRange` — struct with start/end positions
- `Diagnostic` — struct per AC 3.2
- `SqlDialect` — enum per AC 4.1

### AC 5.2 — Entry Points
```swift
// Lexer-only usage
let lexer = SqlLexer(source: String, dialect: SqlDialect)
for token in lexer { ... }  // Sequence conformance

// Full parse
let parser = SqlParser(source: String, dialect: SqlDialect)
let result: ParseResult = parser.parse()
// result.statements: [Statement]
// result.diagnostics: [Diagnostic]

// Single expression parse (for autocomplete/eval)
let exprResult: ExpressionResult = parser.parseExpression("1 + 2 * 3")
// exprResult.expression: Expression?
// exprResult.diagnostics: [Diagnostic]
```

```swift
/// parseExpression signature — returns ExpressionResult including diagnostics
public func parseExpression(_ source: String) -> ExpressionResult

public struct ExpressionResult: Sendable {
    public let expression: Expression?
    public let diagnostics: [Diagnostic]
}
```

### AC 5.3 — Protocol Conformances
- All CST nodes MUST conform to `Equatable`
- All CST nodes MUST conform to `CustomStringConvertible` (debug printing)
- Token and CST types SHOULD conform to `Sendable` (Swift concurrency safety)
- `SqlLexer` MUST conform to `Sequence` and `IteratorProtocol`

---

## 7. Performance

### AC 6.1 — Benchmarks
- **Hardware baseline:** Apple Silicon (M1 or later) or equivalent x86-64
- **Build configuration:** Swift compiler `-O` (optimized) release build
- **Methodology:** Minimum of 3 runs, report median
- **Input:** 10,000-line SQL file with mixed statement types
- Lexing a 10,000-line SQL file MUST complete in under 100ms
- Full CST parsing of the same file MUST complete in under 500ms
- Memory usage MUST be proportional to input size (no unbounded caching)
- CST size must not exceed 20x input byte size

### AC 6.2 — No Recursion Limit Crashes
- Deeply nested expressions (e.g., 1000 levels of parentheses) MUST NOT cause a stack overflow
- The parser should use iterative approaches or explicit stack management for deep nesting
- Parentheses nest at least 1,000 levels, and up to 1,000 set operations can stand in a row. Any other nesting may use 384 KB of stack, less 256 bytes for each level around it; past that, the parser reports `depthLimitExceeded` once and goes on after the over-deep group
- A chain of `AND`, `OR` or `||` can have any length. With more than 100 operands, its tree is balanced, and does not go from left to right. In a chain of any other operator, each one is a level: about 1,500 fit

---

## 8. Testability and Quality

### AC 7.1 — Test Coverage
- Every token type from AC 1.1 MUST have at least one unit test
- Every statement type from AC 2.1 MUST have at least one parse test verifying the CST structure
- Every dialect-specific feature from AC 4.2 MUST have a test under that dialect
- Error recovery scenarios from AC 3 MUST have tests verifying partial CST output and diagnostics
- Round-trip tests: `parse(source).reconstructedSource == source` for valid inputs

### AC 7.2 — Test Input Corpus
- A corpus of real-world SQL files covering each dialect SHOULD be maintained
- Fuzz testing with arbitrary byte sequences (including non-UTF-8 binary data) MUST NOT crash the parser

---

## 9. Source Reconstruction (CST Fidelity)

### AC 8.1 — Lossless Round-Trip
- For any valid SQL input, reconstructing the source text from the CST MUST produce the exact original input (byte-for-byte), including whitespace, comments, and casing
- This is critical for IDE tooling: formatting, refactoring, and code actions depend on it

---

## 10. Summary of Priorities (for phased delivery)

| Phase | Scope |
|-------|-------|
| **P0** | Lexer with all token types, source positions, ANSI dialect, whitespace preservation |
| **P1** | CST parser for SELECT, INSERT, UPDATE, DELETE with expressions, ANSI dialect, error recovery |
| **P2** | DDL (CREATE/ALTER/DROP TABLE/VIEW/INDEX), CTEs, window functions (inline `OVER`, named `WINDOW` clause, `frame_clause` ROWS/RANGE/GROUPS BETWEEN), locking clauses (`FOR UPDATE`/`FOR SHARE`: AC 2.7) |
| **P3** | Multi-dialect support (MySQL, PostgreSQL, SQLite, SQL Server, Oracle) |
| **P4** | DCL, TCL, utility statements, incremental parsing |

---

## 11. Edge Cases

| ID | Expected Behavior |
|----|-------------------|
| AC-EDG-001 | Empty string input produces `StatementListNode` with zero statements and zero diagnostics |
| AC-EDG-002 | Whitespace-and-comments-only input produces zero statements with all trivia preserved |
| AC-EDG-003 | Bare semicolons produce one `EmptyStatementNode` each |
| AC-EDG-004 | `-7` tokenizes as two tokens: `.minus` + `.integerLiteral("7")` (NOT a single negative literal token) |
| AC-EDG-005 | `SELECT , FROM t` — one error, at the comma. The columns around it are empty names; the `FROM` clause parses normally |
| AC-EDG-006 | SQLite: `CREATE TABLE t (col BLOB SUB_TYPE TEXT)` — type parsed as `DataType.unknown(name: "BLOB SUB_TYPE TEXT")` |
| AC-EDG-007 | 500 nested parentheses parse completely. 500 nested subqueries do not overflow the stack: the parser reports `depthLimitExceeded` once and parses the next statement |
| AC-EDG-008 | Mixed line endings (`\r\n`, `\n`, `\r`) in one statement produce accurate per-token positions |
| AC-EDG-009 | Keyword as unquoted alias (`SELECT 1 AS index`) — accepted in non-reserved dialects, diagnostic in strict-reserved dialects |
| AC-EDG-010 | `WHERE a = NULL` produces `.warning` (`SqlDiagnosticCode.nullComparisonWarning`): "'= NULL' is never true; use 'IS NULL'". `SET a = NULL`, `@a = NULL` and `f(a => NULL)` give a value, and produce none |

## 12. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| AC-GAP-001 | **No node for `CREATE TYPE` (P1/P2)** — PG, Oracle, SQL Server UDTs are `.raw`: AC 2.1 | Structural type definitions deferred |
| AC-GAP-002 | **No node for `CREATE SEQUENCE` / `ALTER SEQUENCE` (P1/P2)** — They are `.raw` | Sequence-dependent schemas incomplete |
| AC-GAP-003 | **No node for `REFRESH MATERIALIZED VIEW` (P1/P2)** — It is `.raw`. `CREATE MATERIALIZED VIEW` has one: AC 2.1 | Materialized view refactoring deferred |
| AC-GAP-004 | **No `PIVOT`/`UNPIVOT` (unscheduled)** — They give an error, and the next statement is read | Cross-tabulation queries unstructured |
| AC-GAP-005 | **No `FOR READ ONLY` (PostgreSQL) and `FOR BROWSE` (SQL Server)** — They give an error, and the next statement is read. The clauses that lock rows are read: AC 2.7 | They lock nothing, so a list of locks is complete |
| AC-GAP-006 | **No node for `GROUPING SETS`/`ROLLUP`/`CUBE` (P1)** — `ROLLUP (a, b)` and `CUBE (a)` are function calls. `GROUPING SETS` gives an error, and the next statement is read | Analytical GROUP BY deferred |
| AC-GAP-007 | **Rare forms of expressions** — `BETWEEN SYMMETRIC`, `KEEP (DENSE_RANK ...)`, `NTH_VALUE(...) FROM FIRST`, `JSON_OBJECT('a': b)`, `RETURNING` and `ON EMPTY` in JSON functions, `XMLELEMENT(NAME ...)`, `LISTAGG(a, ',' ON OVERFLOW ...)`, `SUBSTRING(a SIMILAR b ESCAPE c)`, `NEXT VALUE FOR a OVER (...)`, `AT LOCAL`, `U&'a' UESCAPE 'b'`, `COLLATION FOR (a)`, `{d '2020-01-01'}` (MySQL, SQL Server) and `a@b` (Oracle) give an error. In SQLite, `a IS NULL + 1` is read as `(a IS NULL) + 1`, and not as `a IS (NULL + 1)` | In the parentheses of a function, only the rest of these is lost. Behind the others, the next statement is read |
| AC-GAP-008 | **No procedural body parsing** — `BEGIN...END` stored as opaque `RawBodyNode` (a distinct node kind indicating intentionally unparsed content, NOT an `ErrorNode`). Top-level anonymous blocks of Oracle PL/SQL are one `.raw` statement. In those of T-SQL, the statements are read: AC 2.1. | Stored procedure refactoring requires separate parser |

**Future Scope DDL (Tracked, Not P1).** Until these have a node, they are `.raw`:

| Statement | Dialects |
|-----------|----------|
| `CREATE TYPE` | PostgreSQL (composite, enum), Oracle (object), SQL Server (UDT) |
| `CREATE SEQUENCE` / `ALTER SEQUENCE` | PostgreSQL, Oracle, SQL Server 2012+ |
| `REFRESH MATERIALIZED VIEW` | PostgreSQL, Oracle |
| `CREATE EXTENSION` | PostgreSQL |

**Queries:** `TABLE a` in the place of `SELECT * FROM a`, `INTO OUTFILE`, `SEARCH` and `CYCLE` behind a table of `WITH`, `GROUP BY a WITH ROLLUP`, `GROUP BY ALL a`, `GROUP BY DISTINCT a`, `ORDER BY a USING <`, and in Oracle `MODEL` and `WITH FUNCTION` give an error, and the next statement is read.

**Changes:** The same goes for `DELETE a.* FROM b` (MySQL), `RETURNING WITH (OLD AS a)` (PostgreSQL), `SET a.WRITE(...)` (SQL Server), `WHERE CURRENT OF a`, and in Oracle `INSERT ALL`, `LOG ERRORS`, `BULK COLLECT INTO` and a query in the place of the table: `UPDATE (SELECT ...)`.

**Tables:** `JSON_TABLE(... COLUMNS (...))`, `XMLTABLE`, `ROWS FROM (...)`, `TABLESAMPLE`, `SAMPLE (...)`, `PARTITION (...)`, `PARTITION BY (...)` behind a joined table (Oracle), `FOR SYSTEM_TIME` and `AS OF ...` give an error, and the next statement is read.

**Definitions:** So do `ALTER TABLE a ORDER BY b, c` (MySQL), `CREATE TABLE a AS EXECUTE b` (PostgreSQL), `CREATE FULLTEXT INDEX ... (a LANGUAGE 1033)` and a constraint of the table without its `,` (SQL Server), and in Oracle `CREATE INDEX a ON CLUSTER b`, constraints for the columns of a view, `DROP CONSTRAINT a CASCADE DROP INDEX`, and `UPDATE INDEXES` behind the change of a partition.

## 13. File Reader

| ID | Expected Behavior |
|----|-------------------|
| AC-FR-001 | Valid UTF-8 SQL file read and parsed successfully |
| AC-FR-002 | Non-existent path throws `fileNotFound` before lexing |
| AC-FR-003 | Permission-denied file throws `permissionDenied` |
| AC-FR-004 | UTF-8 BOM stripped; first token starts at byte offset 3 |
| AC-FR-005 | Invalid UTF-8 throws `invalidEncoding`; no partial result |
| AC-FR-006 | Empty file produces `ParseResult` with empty `StatementListNode` and no diagnostics |
| AC-FR-007 | Large file (10,000+ lines) supports streaming read without loading entire content first |
| AC-FR-008 | `parseFile(at:dialect:)` produces identical `ParseResult` to `parse(source:dialect:)` for same content |
| AC-FR-009 | CRLF files produce accurate source positions after normalization |

## 14. Integration

| ID | Expected Behavior |
|----|-------------------|
| AC-IN-001 | Fixture `ansi_select.sql` (joins, subquery, CTE, window function) — correct `StatementListNode`, no diagnostics |
| AC-IN-002 | Fixture `mysql_dialect.sql` (backticks, LIMIT, ON DUPLICATE KEY) — correct under `.mysql` |
| AC-IN-003 | Fixture `postgresql_dialect.sql` (`::` casts, `$$` quoting, RETURNING, nested comments) — correct under `.postgresql` |
| AC-IN-004 | Fixture `sqlite_dialect.sql` (PRAGMA, INSERT OR REPLACE, ATTACH) — correct under `.sqlite` |
| AC-IN-005 | Fixture `sqlserver_dialect.sql` (brackets, TOP, GO batches, @@variables) — multiple `StatementListNode` batches under `.sqlServer` |
| AC-IN-006 | Fixture `oracle_dialect.sql` (ROWNUM, CONNECT BY, Q'[...]', MINUS) — correct under `.oracle` |
| AC-IN-007 | Fixture `ddl_create_table.sql` — `CreateTableNode` with all columns and constraints |
| AC-IN-008 | Fixture `error_recovery.sql` (alternating valid/invalid) — valid statements parsed, invalid wrapped in `ErrorNode` |
| AC-IN-009 | `tokenize(_:dialect:)` returns correct token kinds and count |
| AC-IN-010 | `parse(_:dialect:)` returns `hasErrors == false` for valid input |
| AC-IN-011 | `parse(_:dialect:)` returns `hasErrors == true` for input with syntax errors |
| AC-IN-012 | `parseFile(at:dialect:)` with non-existent path throws `fileNotFound` |

## 15. Data Model Reference

> This section consolidates all public type definitions.

| Type | Key Fields |
|------|------------|
| `Token` | `kind: TokenKind`, `text: String`, `range: SourceRange`, `leadingTrivia: [Trivia]`, `trailingTrivia: [Trivia]` |
| `TokenKind` | Cases: keyword, identifier, stringLiteral, integerLiteral, decimalLiteral, hexLiteral, bitLiteral, operator (one case each, or `otherOperator` with its text), punctuation, comment, whitespace, placeholder, batchSeparator, unknown |
| `Trivia` | `pieces`: `.whitespace`, `.newline`, `.singleLineComment`, `.blockComment`, `.command` (a line for the program that runs the script), `.data` (the rows behind `COPY`), each with its text |
| `SourceRange` | `startOffset`, `endOffset`, `startLine`, `startColumn`, `endLine`, `endColumn` (all 0-based, half-open `[start, end)`) |
| `Diagnostic` | `severity: Severity`, `message: String`, `range: SourceRange`, `code: String?` (from ParserCore; SQL parser guarantees non-nil, always a `SqlDiagnosticCode` raw value) |
| `SqlDiagnosticCode` | Enum: `unexpectedToken`, `missingToken`, `unterminatedString`, `unterminatedComment`, `unterminatedQuotedIdentifier`, `invalidEscapeSequence`, `invalidNumericLiteral`, `dialectNotSupported`, `deprecatedSyntax`, `nullComparisonWarning`, `implicitCrossJoin`, `incompleteInput`, `duplicateColumn`, `ambiguousColumnReference`, `unknownDialectFeature`, `depthLimitExceeded` |
| `Severity` | `.error`, `.warning`, `.info` (from ParserCore) |
| `SqlDialect` | `.ansi`, `.mysql`, `.postgresql`, `.sqlite`, `.sqlServer`, `.oracle` + `MySQLDialectOptions.ansiQuotes: Bool` |
| `InsertNode` | `withClause`, `orAction`, `limit` and `isLimitPercent` (`TOP`), `table`, `alias`, `columns`, `source: InsertSource`, `rowAlias` and `rowColumns` (`VALUES (1) AS new (a)` in MySQL), `conflicts: [SqlConflictClause]`, `returning`, `range` |
| `InsertSource` | Enum: `.values`, `.select`, `.defaultValues`, `.execute` (a `call` or an `executeImmediate`) |
| `SqlConflictClause` | `target: [OrderByItem]`, `targetCondition`, `constraint: String?`, `setClauses` (empty: `DO NOTHING`), `whereClause`, `range` |
| `UpdateNode` | `withClause`, `orAction`, `table`, `alias`, `setClauses`, `from`, `joins`, `whereClause`, `orderBy`, `limit`, `isLimitPercent`, `offset`, `returning`, `range`. Without a `from`, the `joins` are those of the `table` |
| `SetClause` | `columns: [String]`, `op: String` (`=`, `:=`, `+=`), `value`, `range`. `column` is the first of the columns |
| `DeleteNode` | The same as `UpdateNode` without the `setClauses`, and `otherTables: [String]` for `DELETE a, b FROM ...` |
| `MergeNode` | `withClause`, `limit`, `isLimitPercent`, `targetTable`, `alias`, `sourceTable: TableRef`, `onCondition`, `clauses: [MergeClause]`, `returning`, `range` |
| `MergeClause` | `match: SqlMergeMatch` (`.matched`, `.notMatched`, `.notMatchedBySource`), `condition`, `action: SqlMergeAction` (`.update`, `.insert`, `.delete`, `.doNothing`), `range` |
| `Statement` | Enum: selectStatement, insertStatement, updateStatement, deleteStatement, mergeStatement, createTableStatement, truncateStatement, callStatement, executeImmediateStatement, grantStatement, ... Each has a `range`, from its first to its last token. `.raw(tokens)` is a statement without a node |
| `Expression` | Enum: binaryExpr, unaryExpr, functionCall, aggregateCall, windowExpr, caseExpr, castExpr, inExpr, betweenExpr, likeExpr, isNullExpr, existsExpr, subquery, ... |
| `SelectNode` | A query: `withClause`, `isDistinct`, `distinctOn`, `columns`, `into`, `from`, `joins`, `whereClause`, `hierarchy`, `groupBy`, `having`, `windows`, `orderBy`, `ordersSiblings`, `limit`, `isLimitPercent`, `isLimitWithTies`, `offset`, `locks: [SqlRowLock]?`, `format`, `setOperation`, `range`. It has no columns if it has `values` (`VALUES (1)`) or `nested` (the query in the parentheses of `(SELECT a) LIMIT 1`) |
| `SqlRowLock` | `strength: SqlLockStrength`, `names: [String]` (behind `OF`), `wait: SqlLockWait?`, `range: SourceRange` |
| `SqlLockStrength` | Enum: `.update`, `.noKeyUpdate`, `.share`, `.keyShare` |
| `SqlLockWait` | Enum: `.noWait`, `.skipLocked`, `.wait(Expression, unit: String?)` |
| `SqlHierarchy` | `start: Expression?`, `condition: Expression`, `isNoCycle: Bool`, `range: SourceRange`. `START WITH ... CONNECT BY ...` (Oracle) |
| `CommonTableExpression` | `name: String`, `columns: [String]?`, `query: Statement`, `range: SourceRange`. The query is a `select`, or a change in PostgreSQL |
| `TableRef` | Enum: `named`, `subquery`, `function`, `lateral`, `joined` (joins in parentheses, or behind a comma), `renamed` (with names for the columns) |
| `SqlColumnAlias` | `name: String`, `type: String?`, `range: SourceRange` |
| `JoinType` | Enum: `.inner`, `.left`, `.right`, `.full`, `.cross`, `.crossApply`, `.outerApply` |
| `SqlCallOptions` | What a call has besides its arguments: `orderBy`, `separator`, `withinGroup`, `filter`, `ignoresNulls`, `window`. A call with any of them is the expression `call(function, options, range)` |
| `SqlWindow` | `name: String?`, `partitionBy: [Expression]`, `orderBy: [OrderByItem]`, `frame: SqlWindowFrame?`, `range: SourceRange` |
| `SqlNamedWindow` | `name: String`, `window: SqlWindow`, `range: SourceRange`. One of the `windows` of a query |
| `SqlWindowFrame` | `unit: SqlFrameUnit`, `start: SqlFrameBound`, `end: SqlFrameBound?`, `exclusion: SqlFrameExclusion?`, `range: SourceRange` |
| `OrderByItem` | `expression: Expression`, `direction: SortDirection?`, `nulls: SqlNullsOrder?`, `range: SourceRange` |
| `ErrorNode` | `rawTokens: [Token]`, `range: SourceRange`, `expectedKinds: [String]`, `diagnostic: Diagnostic` |
| `ParseResult` | `statements: [Statement]`, `diagnostics: [Diagnostic]`, `tokens: [Token]`, `batches: [StatementListNode]` (one for each batch that has a statement), `hasErrors: Bool` |
| `ExpressionResult` | `expression: Expression?`, `diagnostics: [Diagnostic]` |
| `SqlOrAction` | Enum: `.replace`, `.ignore`, `.abort`, `.fail`, `.rollback` (SQLite conflict-algorithm keywords), `.mysqlIgnore` (MySQL `INSERT IGNORE`). The `orAction` of `InsertNode`, `UpdateNode` and `DeleteNode`. |
| `StatementListNode` | CST root node. `children: [Statement]`, `range: SourceRange`. `ParseResult.statements` returns children of this node for convenience. |
| `EmptyStatementNode` | Represents a bare `;` with no statement. `range: SourceRange`. |
| `CreateTableNode` | `ifNotExists`, `isTemporary`, `name`, `columns: [SqlColumnDefinition]`, `constraints: [TableConstraint]`, `likeTables: [String]`, `query: Statement?`, `range` |
| `ColumnConstraint` | Enum: `.primaryKey`, `.notNull`, `.unique`, `.defaultValue`, `.references(table, column, onDelete, onUpdate)`, `.check`, `.autoIncrement`, `.generated`, `.collate`, `.comment` |
| `TableConstraint` | Enum: `.primaryKey`, `.unique`, `.foreignKey(columns, table, columns, onDelete, onUpdate)`, `.check`, `.index(name, columns)`, `.defaultValue(value, column)` (`ADD DEFAULT 1 FOR a` in SQL Server), `.other` (its text: `EXCLUDE ...`) |
| `SqlReferenceAction` | Enum: `.cascade`, `.restrict`, `.noAction`, `.setNull`, `.setDefault` |
| `AlterTableNode` | `tableName`, `ifExists`, `actions: [AlterTableAction]`, `range` |
| `AlterTableAction` | Enum: `.addColumn`, `.addConstraint`, `.dropColumn`, `.dropConstraint`, `.renameColumn`, `.renameTable`, `.modifyColumn`, `.other` (its text) |
| `CreateViewNode` | `name`, `ifNotExists`, `isTemporary`, `isMaterialized`, `columns: [String]?`, `query: Statement`, `range` |
| `CreateIndexNode` | `name`, `ifNotExists`, `tableName`, `columns: [String]`, `parts: [OrderByItem]`, `included: [String]`, `isUnique`, `method: String?`, `whereClause`, `range` |
| `DropTableNode`, `DropViewNode`, `DropIndexNode`, `DropSchemaNode` | `name`, `otherNames: [String]`, `ifExists`, `isCascade`, `range`. An index also has a `tableName` if it is named |
| `TruncateTableNode` | `tableName: String`, `otherTables: [String]`, `range: SourceRange`. Produced by `TRUNCATE TABLE`. |
| `SetNode` | `scope: String?` (`GLOBAL`), `variable: String`, `op: String` (`=`, `:=`, `+=`), `value: Expression`, `others: [SetNode]` (the settings behind the first one), `range: SourceRange` |
| `CallNode` | `procedureName: String`, `arguments: [Expression]`, `into: Expression?`, `range: SourceRange`. An argument with `OUTPUT` is a unary expression |
| `GrantNode`, `DenyNode` | `privileges: [String]`, `objectType: String?`, `onObject: String?`, `otherObjects: [String]`, `toGrantee: String`, `otherGrantees: [String]`, `range`. A `GrantNode` has `isGrantable`, a `DenyNode` has `isCascade` |
| `RevokeNode` | The same with `fromGrantee` in the place of `toGrantee`, `isOptionOnly` (`GRANT OPTION FOR`) and `isCascade` |
| `ExplainNode` | `isAnalyze: Bool`, `options: [String]`, `statement: Statement`, `range` |
| `ShowNode` | `objectType: String` (`FULL COLUMNS`), `rest: String?` (`FROM a`), `range` |
| `DescribeNode` | `tableName: String`, `column: String?`, `range` |
| `VacuumNode` | `options: [String]`, `tableName: String?`, `otherTables: [String]`, `into: Expression?`, `range` |
| `ReturningClauseNode` | `columns: [Expression]` (one with a name is `aliased`), `into: [Expression]`, `intoColumns: [String]?`, `range: SourceRange`. Child of `InsertNode`, `UpdateNode`, `DeleteNode` and `MergeNode`. |
| `ExecuteImmediateNode` | `dynamicSql: Expression`, `intoVariables: [Expression]?`, `usingArguments: [Expression]?`, `range: SourceRange`. Top-level only; inside `BEGIN...END` blocks, handled as raw tokens per `RawBodyNode`. |
| `RawBodyNode` | `tokens: [Token]`, `range: SourceRange`. Stores opaque procedural body content (`BEGIN...END`, `AS...`). NOT an `ErrorNode` — indicates intentionally unparsed content. Referenced by AC-GAP-008. |
| `SetOperation` | `kind: SetOperationKind`, `all: Bool`, `right: SelectNode`, `range: SourceRange`. It is at the query that stands before it. |
| `SetOperationKind` | Enum: `.union`, `.intersect`, `.except`, `.minus` (Oracle; maps to same semantics as `.except`). |
| `WithClauseNode` | `isRecursive: Bool`, `ctes: [CommonTableExpression]`, `range: SourceRange`. Distinguishes `WITH RECURSIVE` from plain `WITH`. |
| `JoinCondition` | Enum: `.on(Expression)`, `.using([String])`, `.natural`. The parser rejects `NATURAL JOIN ... USING(...)` with an error diagnostic. |
| `DataType` | Enum with standard SQL types plus `case unknown(name: String)` fallback for unrecognized types (e.g., SQLite "BLOB SUB_TYPE TEXT"). |

**Batch Separators:**

`GO` (SQL Server) and `/` (Oracle) are NOT SQL statements. They say to the program that runs the script where a batch ends. The lexer emits a `.batchSeparator` token kind, and the parser treats it as a statement boundary. `ParseResult.batches` has a `StatementListNode` for each batch with at least one statement. `ParseResult.statements` has the statements of all batches.

---

## Review Findings & Amendments

> **Note:** All corrections and new criteria below have been integrated into their respective sections above. This section is retained for historical reference and traceability.

### 1. Corrections

- **AC 1.5 (Negative literal):** CORRECTED — `-7` is NOT a single integer literal token. The lexer produces TWO tokens: a `.minus` operator token followed by an `.integerLiteral(7)` token. In SQL, `-` is a unary operator, not part of the literal. This prevents ambiguity in expressions like `5 -7` (subtraction vs negative literal). *(Integrated into AC 1.5 and AC-EDG-004.)*
- **AC 4.1 (Dialect switching):** NARROWED — Dialect change is allowed ONLY before the first call to `parse()` or `tokenize()`. Once tokenization has begun, the dialect is locked. "Without re-instantiation" means the parser object's `.dialect` property can be mutated between parse calls, not mid-parse. This avoids the re-lexing inconsistency. *(Integrated into AC 4.1.)*
- **AC 1.4 (MySQL string quoting):** AMENDED — MySQL `"..."` behavior depends on the `ANSI_QUOTES` SQL mode. Add a sub-flag: `MySQLDialectOptions.ansiQuotes: Bool = false`. When `false` (default), `"..."` is a string literal. When `true`, `"..."` is an identifier quote. The tokenizer must check this flag. *(Integrated into AC 1.4.)*
- **P-06 duplicate term mismatch:** The document uses both "AST" and "CST" interchangeably. RESOLVED — This parser produces a **Concrete Syntax Tree (CST)** with trivia-attached tokens, following the swift-syntax model. All references to "AST" in the document should be read as "CST." The tree preserves all tokens including whitespace and comments via the trivia model (AC 1.7). The round-trip guarantee (AC 8.1) depends on this being a full CST. *(Integrated throughout; terminology updated in all sections.)*
- **AC 1.2 (Source position convention):** RESOLVED — All positions use **0-based lines and 0-based columns** counting UTF-8 byte offsets. This aligns with the Language Server Protocol (LSP) convention for IDE integration. Half-open ranges `[start, end)`. *(Integrated into AC 1.2.)*
- **AC 2.5 vs AC 5.2:** RESOLVED — The top-level container is a `StatementListNode` CST node (not a plain Swift array). `ParseResult.statements` returns the children of this node as `[Statement]` for convenience, but the CST root is `StatementListNode` with its own `SourceRange`. *(Integrated into AC 2.5 and Section 15.)*

### 2. Missing Definitions

**New Statement Types (Added to AC 2.1):**

```
TRUNCATE TABLE — All dialects. Resets table data without logging individual row deletions.
CALL procedure(args) — All dialects (MySQL, PostgreSQL, Oracle, SQL Server as EXEC/EXECUTE).
RETURNING clause — PostgreSQL, Oracle 12c+, MariaDB. Applies to INSERT, UPDATE, DELETE.
  Produces a ReturningClauseNode child on the parent DML statement.
```

*(Integrated into AC 2.1 DML section.)*

**Missing Operators (Added to AC 1.1):**

```
<=>    — MySQL NULL-safe equality operator
~      — PostgreSQL regex match (case-sensitive)
~*     — PostgreSQL regex match (case-insensitive)
!~     — PostgreSQL regex non-match (case-sensitive)
!~*    — PostgreSQL regex non-match (case-insensitive)
@>     — PostgreSQL contains operator (arrays, ranges, JSON)
<@     — PostgreSQL contained-by operator
?      — PostgreSQL JSON existence operator
?|     — PostgreSQL JSON any-existence operator
?&     — PostgreSQL JSON all-existence operator
```

*(Integrated into AC 1.1 as "Dialect-specific operators".)*

**ErrorNode Granularity:**

```swift
/// Error node granularity specification
/// An ErrorNode spans the MINIMUM region needed to contain the error:
/// - For a bad token: covers that single token
/// - For a missing required element (e.g., missing semicolon): zero-width at the expected position
/// - For an unparseable clause: covers from the unexpected token to the next sync point
/// - For an unparseable statement: covers from the unexpected token to the next statement boundary
/// ErrorNode NEVER spans multiple statements. Statement boundaries are always recovery points.
public struct ErrorNode: Sendable, Equatable {
    public let rawTokens: [Token]       // The tokens consumed by this error
    public let range: SourceRange
    public let expectedKinds: [String]  // What the parser expected (for IDE completion)
    public let diagnostic: Diagnostic
}
```

*(Integrated into AC 3.1.)*

**Statement Boundary Keywords for Error Recovery:**

The following tokens serve as statement boundaries for panic-mode recovery: `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `CREATE`, `ALTER`, `DROP`, `TRUNCATE`, `GRANT`, `REVOKE`, `BEGIN`, `COMMIT`, `ROLLBACK`, `SAVEPOINT`, `WITH`, `MERGE`, `EXPLAIN`, `USE`, `SET`, `SHOW`, `DESCRIBE`, `CALL`, `EXECUTE`, `EXEC`, `;`, `GO` (SQL Server batch separator), and EOF.

*(Integrated into AC 3.1.)*

**parseExpression Return Type:**

```swift
/// Updated to include diagnostics
public func parseExpression(_ source: String) -> ExpressionResult

public struct ExpressionResult: Sendable {
    public let expression: Expression?
    public let diagnostics: [Diagnostic]
}
```

*(Integrated into AC 5.2.)*

**SQLite Unknown Type Fallback:**

```swift
/// For SQLite's permissive type affinity system
public enum DataType: Sendable, Equatable {
    // ... existing standard types ...
    case unknown(name: String) // Fallback for unrecognized type names (e.g., SQLite "BLOB SUB_TYPE TEXT")
}
```

*(Integrated into AC 2.3.)*

**Future Scope DDL (Tracked, Not P1):**

```
CREATE TYPE         — PostgreSQL (composite, enum), Oracle (object), SQL Server (UDT)
CREATE SEQUENCE     — PostgreSQL, Oracle, SQL Server 2012+
ALTER SEQUENCE      — All supporting dialects
CREATE MATERIALIZED VIEW — PostgreSQL, Oracle
REFRESH MATERIALIZED VIEW — PostgreSQL
CREATE EXTENSION    — PostgreSQL
```

*(Integrated into Section 12.)*

**GO Batch Separator (SQL Server):**

`GO` is NOT a SQL statement. It is a client-tool batch boundary directive. The lexer emits a `.batchSeparator` token kind. The parser treats it as a statement boundary that terminates the current `StatementListNode` and starts a new one. `ParseResult` for SQL Server scripts returns a `[StatementListNode]` array (one per batch) rather than a single `StatementListNode`.

*(Integrated into Section 15.)*

### 3. Clarifications

**CST with Trivia Model:**
This parser builds a **Concrete Syntax Tree (CST)** using the trivia model (similar to swift-syntax and Roslyn). Every `Token` carries `leadingTrivia` and `trailingTrivia` arrays containing whitespace and comment fragments. The CST is fully lossless: `cst.reconstructedSource == originalSource`. The term "AST" appearing elsewhere in this document should be read as "CST."

*(Integrated as terminology note in Section 1 and throughout.)*

**Dialect-Specific CST Nodes:**
Dialect-specific constructs use a SINGLE polymorphic node type with optional dialect-specific fields. Example: `SetOperationNode` has a `kind: SetOperationKind` enum with cases `.union`, `.intersect`, `.except`, `.minus` (Oracle). The `.minus` case maps to the same semantics as `.except`. There is NOT a separate CST type per dialect.

*(Integrated into Section 15 data model: `SetOperationNode`, `SetOperationKind`.)*

**Expression Precedence:**
Operator precedence is resolved DURING parsing (not deferred). The parser uses a Pratt parsing / precedence climbing algorithm for expressions. The resulting CST encodes precedence via tree structure — higher-precedence operations are deeper in the tree. The Pratt parser uses an explicit precedence table, NOT recursive descent per precedence level, avoiding deep call stacks.

*(Integrated into AC 2.2.)*

**Procedural Body Handling:**
`CREATE FUNCTION/PROCEDURE/TRIGGER` bodies are stored as a `RawBodyNode` containing the sequence of tokens between `BEGIN`...`END` (or `AS`...end-of-statement for SQL Server). These tokens are NOT parsed into a statement tree. The `RawBodyNode` is NOT an `ErrorNode` — it is a distinct node kind indicating intentionally unparsed content. Top-level `BEGIN...END` anonymous blocks (Oracle PL/SQL, SQL Server T-SQL) are stored the same way.

*(Integrated into AC-GAP-008 and Section 15 `RawBodyNode` entry.)*

**Recursive CTE Flag:**
`WithClauseNode` carries a `isRecursive: Bool` flag to distinguish `WITH RECURSIVE` from plain `WITH`.

*(Integrated into Section 15 `WithClauseNode` entry.)*

**NATURAL JOIN + USING Mutual Exclusivity:**
`JoinClauseNode` has `condition: JoinCondition?` where `JoinCondition` is an enum: `.on(Expression)`, `.using([String])`, `.natural`. The parser rejects `NATURAL JOIN ... USING(...)` with an error diagnostic.

*(Integrated into Section 15 `JoinCondition` entry.)*

**Performance Benchmark Methodology:**
- Hardware: Apple Silicon (M1 or later) or equivalent x86-64
- Swift compiler: `-O` (optimized) release build
- Measurement: minimum of 3 runs, report median
- Input: 10,000-line SQL file with mixed statement types
- Lexing target: <100ms
- Full CST parse target: <500ms
- Memory: CST size must not exceed 20x input byte size

*(Integrated into AC 6.1.)*

**FETCH / OFFSET (SQL Server):**
SQL Server requires `OFFSET N ROWS FETCH NEXT M ROWS ONLY` — `FETCH` cannot appear without a preceding `OFFSET`. The parser enforces this in SQL Server dialect mode and emits an error if `FETCH` appears without `OFFSET`.

*(Integrated into AC 4.2 SQL Server entry.)*

### 4. New Criteria

**AC-LEX-NEW-01:** `-7` produces TWO tokens: `.minus` at offset 0 and `.integerLiteral("7")` at offset 1. NOT a single literal token.

*(Integrated as new AC-LEX-NEW-01 subsection in Section 2.)*

**AC-STMT-NEW-01:** `TRUNCATE TABLE users;` parses to a `TruncateTableNode` with `tableName: "users"`.

*(Integrated into AC 2.1 and Section 15.)*

**AC-STMT-NEW-02:** `CALL my_procedure('arg1', 42);` parses to a `CallNode` with `procedureName: "my_procedure"` and `arguments: [StringLiteral("arg1"), IntegerLiteral(42)]`.

*(Integrated into AC 2.1 and Section 15.)*

**AC-STMT-NEW-03:** `INSERT INTO t (a) VALUES (1) RETURNING *;` (PostgreSQL) parses to an `InsertNode` with a `returning: ReturningClauseNode` child containing a wildcard column reference.

*(Integrated into AC 2.1 and Section 15.)*

**AC-STMT-NEW-04:** `DELETE FROM t WHERE id = 1 RETURNING id, name;` (PostgreSQL) produces a `DeleteNode` with `returning: ReturningClauseNode`.

*(Integrated into AC 2.1 and Section 15.)*

**AC-DIAL-NEW-01:** MySQL with `.ansiQuotes = false`: `SELECT "hello"` tokenizes `"hello"` as `.stringLiteral`. With `.ansiQuotes = true`: `SELECT "hello"` tokenizes `"hello"` as `.quotedIdentifier`.

*(Integrated into AC 1.4.)*

**AC-DIAL-NEW-02:** SQL Server `GO` produces a `.batchSeparator` token. A script with `GO` between statements produces multiple `StatementListNode` batches.

*(Integrated into Section 15.)*

**AC-EXPR-NEW-01:** `parseExpression("1 + 2 * 3")` returns `ExpressionResult` with `expression` being a binary `+` node whose right child is a binary `*` node (precedence resolved at parse time).

*(Integrated into AC 5.2 example.)*

**AC-ERR-NEW-01:** An `ErrorNode` in a `SELECT` clause (e.g., `SELECT , FROM t`) covers only the unexpected comma token. The `FROM` clause parses normally as a sibling node.

*(Integrated into AC 3.1 ErrorNode granularity.)*

**AC-TYPE-NEW-01:** SQLite `CREATE TABLE t (col BLOB SUB_TYPE TEXT)` parses the column type as `DataType.unknown(name: "BLOB SUB_TYPE TEXT")`.

*(Integrated into AC 2.3.)*

### 5. Resolved Questions

**RQ-1: Should `INSERT OR REPLACE` / `INSERT IGNORE` be distinct CST nodes or variants on `InsertNode`?**
**Decision:** Single `InsertNode` with `orAction: SqlOrAction?` enum. Cases: `.replace`, `.ignore`, `.abort`, `.fail`, `.rollback` (covering all five SQLite conflict-algorithm keywords) and `.mysqlIgnore` for MySQL's syntactically distinct `INSERT IGNORE` form. Follows the established "single polymorphic node with optional dialect-specific fields" pattern from Section 3.

*(Integrated into Section 15 `SqlOrAction` entry.)*

**RQ-2: Should `SELECT FOR UPDATE` / `FOR SHARE` locking clauses be in P1?**
**Decision:** No. Defer to P2 alongside CTEs and window functions. Multi-dialect locking syntax doesn't belong in P1's ANSI-only scope. The parser emits `ErrorNode` if encountered in P1, which is acceptable for IDE tooling. Add a note to AC 2.1 marking `FOR UPDATE` / `FOR SHARE` / `FOR NO KEY UPDATE` / `FOR KEY SHARE` as P2.

*(Integrated into AC 2.1 note and Section 10 P2 scope, and since then built: AC 2.7.)*

**RQ-3: Should `GROUPING SETS`, `ROLLUP`, `CUBE` GROUP BY extensions be in P1?**
**Decision:** No. Defer to P2 alongside window functions (same analytical-SQL feature cluster). Reserve a `groupingKind: GroupingKind` enum field in the `GROUP BY` node now for forward compatibility, but do not implement parsing in P1.

*(Integrated into AC-GAP-006.)*

**RQ-4: Should `WINDOW` clause (named window definitions) be in P1?**
**Decision:** No, but must land in P2 alongside window function expression parsing. Named windows (`WINDOW w AS (...)`) and inline `OVER (...)` are inseparable features — IDE completions for window arguments need named window scope. Clarify that P2 "window functions" means the full window feature set: inline `OVER`, named `WINDOW` clause, and `frame_clause` (ROWS/RANGE/GROUPS BETWEEN).

*(Integrated into Section 10 P2 scope clarification, and since then built: AC 2.2.)*

**RQ-5: Should the parser accept non-SQL binary data without crashing (fuzz testing scope)?**
**Decision:** Yes. Hard requirement. The parser MUST NOT crash on any byte sequence, including arbitrary binary data. The lexer treats unrecognized bytes as `Unknown` tokens and continues. AC 7.2 is strengthened from SHOULD to MUST: "Fuzz testing with arbitrary byte sequences (including non-UTF-8 binary data) MUST NOT crash the parser."

*(Integrated into AC 7.2.)*

**RQ-6: Should `PIVOT`/`UNPIVOT` be tracked as future scope?**
**Decision:** Yes. Track explicitly as future scope, unscheduled (not assigned to P0-P4). Add `.pivot(PivotNode)` and `.unpivot(UnpivotNode)` placeholder cases in the `FromClauseItem` enum now to avoid a breaking change later. Follows the pattern used for `CREATE TYPE`, `CREATE SEQUENCE` in the existing Future Scope DDL list.

*(Integrated into AC-GAP-004.)*

**RQ-7: Should `EXECUTE IMMEDIATE` be parsed or treated as procedural body content?**
**Decision:** Parse as a distinct statement node at top level. `ExecuteImmediateNode` with fields `dynamicSql: Expression`, `intoVariables: [Expression]?`, `usingArguments: [Expression]?`. Inside `BEGIN...END` blocks, `EXECUTE IMMEDIATE` is handled as raw tokens per the existing `RawBodyNode` rules. The boundary: top-level = parsed statement; inside procedural body = raw tokens.

*(Integrated into AC 2.1 Utility section and Section 15 `ExecuteImmediateNode` entry.)*

**RQ-8: Should warning-level diagnostics be defined for deprecated syntax?**
**Decision:** Yes. Define `SqlDiagnosticCode.deprecatedSyntax` with `.warning` severity. Initial list: SQL Server `!<` / `!>` (suggest `>=` / `<=`), Oracle `(+)` outer join syntax (suggest ANSI `LEFT OUTER JOIN`). Each warning includes the deprecated token's `SourceRange` and a suggested replacement in the message text. Consumers can suppress specific warning codes programmatically via the optional error code field (AC 3.2).

*(Integrated into AC 3.2 `SqlDiagnosticCode` table and AC 4.2 Oracle entry.)*
