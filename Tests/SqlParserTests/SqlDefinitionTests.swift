import ParserCore
import SqlParser
import Testing

@Suite("SQL definitions")
struct SqlDefinitionTests {
  private static let dialects: [SqlDialect] = [.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle]

  // MARK: - Columns

  @Test("AC 2.3: a type can have several words, an array or a list of values", arguments: [
    (SqlDialect.mysql, "a int unsigned", "a INT UNSIGNED"), (.mysql, "a decimal(10, 2) unsigned zerofill", "a DECIMAL(10,2) UNSIGNED ZEROFILL"),
    (.mysql, "a mediumint(8) signed", "a MEDIUMINT(8) SIGNED"), (.mysql, "a enum('b','c d')", "a ENUM('b','c d')"), (.mysql, "a set('b')", "a SET('b')"),
    (.mysql, "a tinyint(1)", "a TINYINT"), (.mysql, "a long varchar", "a LONG VARCHAR"), (.mysql, "a long varbinary", "a LONG VARBINARY"), (.ansi, "a int unsigned", "a INT UNSIGNED"),
    (.postgresql, "a character varying(100)", "a VARCHAR(100)"), (.postgresql, "a character(5)", "a CHAR(5)"), (.postgresql, "a text[]", "a TEXT[]"),
    (.postgresql, "a varchar(5)[3][]", "a VARCHAR(5)[3][]"), (.postgresql, "a int ARRAY[4]", "a INT ARRAY[4]"), (.postgresql, "a int ARRAY", "a INT ARRAY"),
    (.postgresql, "a timestamp with time zone", "a TIMESTAMP WITH TIME ZONE"), (.postgresql, "a timestamp(3) without time zone", "a TIMESTAMP"),
    (.postgresql, "a time without time zone", "a TIME"), (.postgresql, "a double precision", "a DOUBLE"), (.postgresql, "a bit varying(5)", "a BIT VARYING(5)"),
    (.postgresql, "a public.mood", "a PUBLIC.MOOD"), (.postgresql, "a geometry(Point,4326)", "a GEOMETRY(POINT,4326)"),
    (.postgresql, "a interval year to month", "a INTERVAL YEAR TO MONTH"), (.postgresql, "a interval", "a INTERVAL"), (.postgresql, #"a "char""#, "a char"),
    (.sqlite, "a UNSIGNED BIG INT", "a UNSIGNED BIG INT"), (.sqlite, "a BLOB SUB_TYPE TEXT", "a BLOB SUB_TYPE TEXT"), (.sqlite, "a", "a "),
    (.sqlite, "a VARYING CHARACTER(255)", "a VARYING CHARACTER(255)"), (.sqlite, "a INT storage", "a INT STORAGE"),
    (.sqlServer, "[a] [int]", "a INT"), (.sqlServer, "[a] [nvarchar](50)", "a NVARCHAR(50)"), (.sqlServer, "[a] [nvarchar](max)", "a NVARCHAR(MAX)"),
    (.sqlServer, "[a] [decimal](10, 2)", "a DECIMAL(10,2)"), (.sqlServer, "[a] [datetime2](7)", "a DATETIME2(7)"), (.sqlServer, "a [dbo].[Kind]", "a DBO.KIND"),
    (.oracle, #""A" NUMBER(6,0)"#, "A NUMBER(6,0)"), (.oracle, "a NUMBER(*,0)", "a NUMBER(*,0)"), (.oracle, "a VARCHAR2(20 BYTE)", "a VARCHAR2(20 BYTE)"),
    (.oracle, "a TIMESTAMP (6)", "a TIMESTAMP"), (.oracle, "a TIMESTAMP (6) WITH LOCAL TIME ZONE", "a TIMESTAMP(6) WITH LOCAL TIME ZONE"),
    (.oracle, "a INTERVAL DAY (3) TO SECOND (0)", "a INTERVAL DAY(3) TO SECOND(0)"), (.oracle, "a LONG RAW", "a LONG RAW"),
    (.ansi, "a national character varying(5)", "a NVARCHAR(5)"), (.ansi, "a nchar varying(5)", "a NVARCHAR(5)"), (.ansi, "a national char(5)", "a NCHAR(5)"),
    (.mysql, "a national varchar(5)", "a NVARCHAR(5)"),
    (.ansi, "a character large object(5)", "a CHARACTER LARGE OBJECT(5)"), (.ansi, "a binary varying(5)", "a VARBINARY(5)"),
  ])
  func types(dialect: SqlDialect, column: String, tree: String) {
    #expect(read("CREATE TABLE t (\(column) NOT NULL, z INT)", dialect) == "CREATE TABLE t (\(tree) NOT NULL, z INT)")
  }

  @Test("AC 2.1: a column has the constraints of each dialect", arguments: [
    (SqlDialect.mysql, "a int NOT NULL AUTO_INCREMENT PRIMARY KEY COMMENT 'b c'", "a INT NOT NULL AUTO_INCREMENT PRIMARY KEY COMMENT 'b c'"),
    (.mysql, "a varchar(9) CHARACTER SET latin1 COLLATE latin1_bin DEFAULT ''", "a VARCHAR(9) COLLATE latin1_bin DEFAULT ''"),
    (.mysql, "a varchar(9) CHARSET ascii NULL", "a VARCHAR(9)"), (.mysql, "a int KEY", "a INT PRIMARY KEY"), (.mysql, "a int UNIQUE KEY NOT NULL", "a INT UNIQUE NOT NULL"),
    (.mysql, "a timestamp NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP", "a TIMESTAMP DEFAULT CURRENT_TIMESTAMP"),
    (.mysql, "a datetime(6) DEFAULT NOW(6) ON UPDATE NOW(6) NOT NULL", "a DATETIME DEFAULT NOW(6) NOT NULL"),
    (.mysql, "a varchar(9) GENERATED ALWAYS AS (concat(b, 'c')) VIRTUAL", "a VARCHAR(9) AS (CONCAT(b, 'c'))"), (.mysql, "a int AS (b + 1) STORED NOT NULL", "a INT AS ({b + 1}) NOT NULL"),
    (.mysql, "a point NOT NULL SRID 4326 INVISIBLE COLUMN_FORMAT FIXED STORAGE DISK", "a POINT NOT NULL"),
    (.mysql, "a int REFERENCES b (c) MATCH FULL ON DELETE CASCADE ON UPDATE NO ACTION", "a INT REFERENCES b (c) ON DELETE CASCADE ON UPDATE NO ACTION"),
    (.postgresql, "a varchar DEFAULT 'b'::character varying NOT NULL", "a VARCHAR DEFAULT CAST('b' AS CHARACTER VARYING) NOT NULL"),
    (.postgresql, "a text[] DEFAULT '{}'::text[]", "a TEXT[] DEFAULT CAST('{}' AS TEXT[])"), (.postgresql, "a int DEFAULT 1 + 2 * 3 NOT NULL", "a INT DEFAULT {1 + {2 * 3}} NOT NULL"),
    (.postgresql, #"a text DEFAULT 'b' COLLATE "C" UNIQUE"#, "a TEXT DEFAULT 'b' COLLATE C UNIQUE"), (.postgresql, #"a text COLLATE pg_catalog."default" NOT NULL"#, "a TEXT COLLATE pg_catalog.default NOT NULL"),
    (.postgresql, "a float8 GENERATED ALWAYS AS ((b * c)) STORED", "a FLOAT8 AS (({b * c}))"),
    (.postgresql, "a bigint GENERATED BY DEFAULT AS IDENTITY (START WITH 10) PRIMARY KEY", "a BIGINT AUTO_INCREMENT PRIMARY KEY"),
    (.postgresql, "a int REFERENCES b ON DELETE SET NULL (a) DEFERRABLE INITIALLY DEFERRED NOT NULL", "a INT REFERENCES b ON DELETE SET NULL NOT NULL"),
    (.postgresql, "a int REFERENCES b ON UPDATE RESTRICT NOT DEFERRABLE CHECK (a > 0) NO INHERIT", "a INT REFERENCES b ON UPDATE RESTRICT CHECK ({a > 0})"),
    (.postgresql, "a int CONSTRAINT b NOT NULL CONSTRAINT c UNIQUE NULLS NOT DISTINCT", "a INT NOT NULL UNIQUE"), (.postgresql, "a text STORAGE EXTERNAL COMPRESSION lz4", "a TEXT"),
    (.sqlite, "a INTEGER PRIMARY KEY AUTOINCREMENT", "a INTEGER PRIMARY KEY AUTO_INCREMENT"), (.sqlite, "a INTEGER PRIMARY KEY ASC ON CONFLICT REPLACE AUTOINCREMENT", "a INTEGER PRIMARY KEY AUTO_INCREMENT"),
    (.sqlite, "a TEXT NOT NULL ON CONFLICT IGNORE UNIQUE ON CONFLICT FAIL", "a TEXT NOT NULL UNIQUE"), (.sqlite, "a DEFAULT -1", "a  DEFAULT {- 1}"),
    (.sqlite, "a DEFAULT (datetime('now')) COLLATE NOCASE", "a  DEFAULT (DATETIME('now')) COLLATE NOCASE"), (.sqlite, "a AS (b || 'c') STORED", "a  AS ({b || 'c'})"),
    (.sqlServer, "[a] [int] IDENTITY(1,1) NOT FOR REPLICATION NOT NULL", "a INT AUTO_INCREMENT NOT NULL"), (.sqlServer, "[a]  AS ([b]*(2)) PERSISTED", "a  AS ({b * (2)})"),
    (.sqlServer, "a AS (b + c) / 2 PERSISTED NOT NULL", "a  AS ({({b + c}) / 2}) NOT NULL"), (.sqlServer, "a AS b", "a  AS (b)"), (.sqlServer, "a AS USER_NAME()", "a  AS (USER_NAME())"),
    (.sqlServer, "a AS dbo.f(b) COLLATE c UNIQUE", "a  AS ({DBO.F(b) COLLATE c}) UNIQUE"), (.ansi, "a AS b * 2 CHECK (a > 1)", "a  AS ({b * 2}) CHECK ({a > 1})"),
    (.sqlServer, "a uniqueidentifier ROWGUIDCOL NOT NULL", "a UNIQUEIDENTIFIER NOT NULL"), (.sqlServer, "a int CONSTRAINT b DEFAULT ((0)) WITH VALUES", "a INT DEFAULT ((0))"),
    (.sqlServer, "a int FOREIGN KEY REFERENCES b(c) ON DELETE SET DEFAULT", "a INT REFERENCES b (c) ON DELETE SET DEFAULT"),
    (.sqlServer, "a int PRIMARY KEY CLUSTERED WITH (FILLFACTOR = 80) ON [PRIMARY]", "a INT PRIMARY KEY"), (.sqlServer, "a datetime2 GENERATED ALWAYS AS ROW START HIDDEN NOT NULL", "a DATETIME2 NOT NULL"),
    (.sqlServer, "a datetime2 GENERATED ALWAYS AS ROW END NOT NULL", "a DATETIME2 NOT NULL"),
    (.sqlServer, "a int SPARSE NULL MASKED WITH (FUNCTION = 'default()')", "a INT"), (.sqlServer, "a xml COLUMN_SET FOR ALL_SPARSE_COLUMNS NOT NULL", "a XML NOT NULL"),
    (.sqlServer, "a varchar(9) COLLATE b ENCRYPTED WITH (COLUMN_ENCRYPTION_KEY = c) NOT NULL", "a VARCHAR(9) COLLATE b NOT NULL"),
    (.oracle, "a NUMBER NOT NULL ENABLE", "a NUMBER NOT NULL"), (.oracle, #"a DATE CONSTRAINT "B" NOT NULL ENABLE DEFAULT SYSDATE"#, "a DATE NOT NULL DEFAULT SYSDATE"),
    (.ansi, "a INT CONSTRAINT b.c NOT NULL CONSTRAINT select UNIQUE", "a INT NOT NULL UNIQUE"),
    (.oracle, "a NUMBER GENERATED ALWAYS AS IDENTITY MINVALUE -5 MAXVALUE 9999999999999999999999999999 INCREMENT BY 1 START WITH 1 CACHE 20 NOORDER  NOCYCLE  NOKEEP  NOSCALE  NOT NULL ENABLE",
      "a NUMBER AUTO_INCREMENT NOT NULL"),
    (.postgresql, "a INT GENERATED ALWAYS AS (start * 2) STORED", "a INT AS ({start * 2})"), (.sqlite, "a INT AS (start)", "a INT AS (start)"),
    (.oracle, "a NUMBER GENERATED AS IDENTITY", "a NUMBER AUTO_INCREMENT"), (.oracle, "a NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY", "a NUMBER AUTO_INCREMENT"), (.oracle, "a NUMBER DEFAULT ON NULL 0 NOT NULL", "a NUMBER DEFAULT 0 NOT NULL"),
    (.oracle, "a NUMBER REFERENCES b ON DELETE CASCADE ENABLE NOVALIDATE VISIBLE", "a NUMBER REFERENCES b ON DELETE CASCADE"),
    (.oracle, "a RAW(16) DEFAULT SYS_GUID() PRIMARY KEY USING INDEX TABLESPACE b", "a RAW(16) DEFAULT SYS_GUID() PRIMARY KEY"),
    (.ansi, "a int DEFAULT 1 CHECK (a > 1 AND a < 2) REFERENCES b (c)", "a INT DEFAULT 1 CHECK ({{a > 1} AND {a < 2}}) REFERENCES b (c)"),
  ])
  func columns(dialect: SqlDialect, column: String, tree: String) {
    #expect(read("CREATE TABLE t (\(column), z INT)", dialect) == "CREATE TABLE t (\(tree), z INT)")
    #expect(read("ALTER TABLE t ADD COLUMN \(column)", dialect) == "ALTER TABLE t ADD COLUMN \(tree)")
  }

  @Test("AC 2.6: a word of a constraint is also the name of a column", arguments: [
    "key TEXT PRIMARY KEY", "index INT", "key VARCHAR(10) NOT NULL", "comment TEXT", "check INT", "period DATE", "key ENUM('a')", "identity INT", "storage TEXT NOT NULL", "fulltext TEXT", "enable INT",
  ])
  func namesOfColumns(column: String) {
    for dialect in [SqlDialect.ansi, .postgresql, .sqlite, .oracle] {
      #expect(read("CREATE TABLE t (a INT, \(column))", dialect) == "CREATE TABLE t (a INT, \(column))")
    }
  }

  // MARK: - Tables

  @Test("AC 2.1: a table has the constraints and keys of each dialect", arguments: [
    (SqlDialect.mysql, "PRIMARY KEY (`a`,`b`) USING BTREE", "PRIMARY KEY (a, b)"), (.mysql, "UNIQUE KEY `u` (`a`(20),b DESC)", "UNIQUE (a, b)"), (.mysql, "UNIQUE `u` (a)", "UNIQUE (a)"),
    (.mysql, "UNIQUE INDEX (a) COMMENT 'b'", "UNIQUE (a)"), (.mysql, "KEY `i` (`c`) USING BTREE", "INDEX i (c)"), (.mysql, "KEY i USING HASH (c) KEY_BLOCK_SIZE = 8", "INDEX i (c)"),
    (.mysql, "KEY `e` ((lower(`a`)), b)", "INDEX e ((lower(`a`)), b)"), (.mysql, "INDEX (d DESC)", "INDEX (d)"), (.mysql, "FULLTEXT KEY `f` (`a`) WITH PARSER ngram", "INDEX f (a)"),
    (.mysql, "SPATIAL INDEX (p)", "INDEX (p)"), (.mysql, "FULLTEXT f (a)", "INDEX f (a)"), (.mysql, "CONSTRAINT FOREIGN KEY x (c) REFERENCES d (e)", "FOREIGN KEY (c) REFERENCES d (e)"),
    (.mysql, "CONSTRAINT `x` FOREIGN KEY (`c`) REFERENCES `d` (`e`) ON DELETE SET NULL ON UPDATE CASCADE", "FOREIGN KEY (c) REFERENCES d (e) ON DELETE SET NULL ON UPDATE CASCADE"),
    (.mysql, "CONSTRAINT x CHECK ((`a` > 0)) NOT ENFORCED", "CHECK (({a > 0}))"), (.ansi, "KEY i (c)", "INDEX i (c)"),
    (.ansi, "CONSTRAINT a.b FOREIGN KEY (c) REFERENCES d", "FOREIGN KEY (c) REFERENCES d"),
    (.postgresql, "CONSTRAINT x PRIMARY KEY (a) INCLUDE (b) WITH (fillfactor=70) USING INDEX TABLESPACE y", "PRIMARY KEY (a)"), (.postgresql, "UNIQUE NULLS NOT DISTINCT (a)", "UNIQUE (a)"),
    (.postgresql, "FOREIGN KEY (a, b) REFERENCES c.d MATCH FULL ON UPDATE RESTRICT DEFERRABLE", "FOREIGN KEY (a, b) REFERENCES c.d ON UPDATE RESTRICT"),
    (.postgresql, "CONSTRAINT x EXCLUDE USING gist (a WITH &&, b WITH =) WHERE (c)", "EXCLUDE USING gist (a WITH &&, b WITH =) WHERE (c)"),
    (.postgresql, "CONSTRAINT x NOT NULL a NO INHERIT NOT VALID", "NOT NULL a NO INHERIT NOT VALID"), (.postgresql, "NOT NULL a NO INHERIT", "NOT NULL a NO INHERIT"),
    (.sqlite, #"PRIMARY KEY("a" AUTOINCREMENT)"#, "PRIMARY KEY (a)"), (.sqlite, "UNIQUE (a, b COLLATE NOCASE) ON CONFLICT REPLACE", "UNIQUE (a, b)"),
    (.sqlite, "FOREIGN KEY(a) REFERENCES b ON DELETE NO ACTION NOT DEFERRABLE INITIALLY IMMEDIATE", "FOREIGN KEY (a) REFERENCES b ON DELETE NO ACTION"),
    (.sqlServer, "CONSTRAINT [x] PRIMARY KEY CLUSTERED \n(\n\t[a] ASC\n)WITH (PAD_INDEX = OFF, IGNORE_DUP_KEY = OFF) ON [PRIMARY]", "PRIMARY KEY (a)"),
    (.sqlServer, "UNIQUE NONCLUSTERED ([a] ASC, [b] DESC)", "UNIQUE (a, b)"), (.sqlServer, "INDEX i NONCLUSTERED (b)", "INDEX i (b)"), (.sqlServer, "INDEX i UNIQUE CLUSTERED (b) WHERE (c > 1)", "INDEX i (b)"),
    (.sqlServer, "INDEX i (b) WHERE c > 1 AND d IS NOT NULL WITH (e = f)", "INDEX i (b)"),
    (.sqlServer, "PERIOD FOR SYSTEM_TIME (a, b)", "PERIOD FOR SYSTEM_TIME (a, b)"),
    (.oracle, #"CONSTRAINT "X" PRIMARY KEY ("A") USING INDEX PCTFREE 10 STORAGE(INITIAL 65536 NEXT 1) TABLESPACE "U"  ENABLE"#, "PRIMARY KEY (A)"),
    (.oracle, "CONSTRAINT x FOREIGN KEY (a) REFERENCES b (c) ON DELETE CASCADE ENABLE", "FOREIGN KEY (a) REFERENCES b (c) ON DELETE CASCADE"),
    (.oracle, #"SUPPLEMENTAL LOG GROUP "G" ("A", "B") ALWAYS"#, #"SUPPLEMENTAL LOG GROUP "G" ("A", "B") ALWAYS"#),
    (.oracle, "SUPPLEMENTAL LOG DATA (PRIMARY KEY, ALL) COLUMNS", "SUPPLEMENTAL LOG DATA (PRIMARY KEY, ALL) COLUMNS"),
  ])
  func constraints(dialect: SqlDialect, constraint: String, tree: String) {
    #expect(read("CREATE TABLE t (z INT, \(constraint), CHECK (z > 1))", dialect) == "CREATE TABLE t (z INT, \(tree), CHECK ({z > 1}))")
    #expect(read("ALTER TABLE t ADD \(constraint), ADD CHECK (z > 1)", dialect) == "ALTER TABLE t ADD \(tree), ADD CHECK ({z > 1})")
  }

  @Test("AC 2.1: CREATE TABLE has the options of each dialect", arguments: [
    (SqlDialect.mysql, "CREATE TABLE t (a INT) ENGINE=InnoDB AUTO_INCREMENT=42 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin, COMMENT='b;c' UNION=(d, e)", "CREATE TABLE t (a INT)"),
    (.mysql, "CREATE TABLE t (a INT) PARTITION BY RANGE (a) (PARTITION p0 VALUES LESS THAN (10) ENGINE = InnoDB, PARTITION p1 VALUES LESS THAN MAXVALUE)", "CREATE TABLE t (a INT)"),
    (.mysql, "CREATE TEMPORARY TABLE IF NOT EXISTS t (a INT)", "CREATE TEMPORARY TABLE IF NOT EXISTS t (a INT)"), (.mysql, "CREATE TABLE t LIKE a.b", "CREATE TABLE t LIKE a.b"),
    (.mysql, "CREATE TABLE t (LIKE b)", "CREATE TABLE t LIKE b"), (.mysql, "CREATE TABLE t (a INT) ENGINE=MEMORY SELECT 1 AS a", "CREATE TABLE t (a INT) AS SELECT 1 AS a"),
    (.mysql, "CREATE TABLE t (a INT)\nAS\nSELECT 1", "CREATE TABLE t (a INT) AS SELECT 1"), (.mysql, "CREATE TABLE t (a INT) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_bin", "CREATE TABLE t (a INT)"), (.mysql, "CREATE TABLE t SELECT 1", "CREATE TABLE t AS SELECT 1"),
    (.postgresql, "CREATE TABLE t (LIKE a INCLUDING ALL EXCLUDING INDEXES, b INT, LIKE c)\nINHERITS (d)\nWITH (fillfactor=70) TABLESPACE e", "CREATE TABLE t (b INT) LIKE a, c, d"),
    (.postgresql, "CREATE TEMP TABLE t ON COMMIT DROP AS SELECT 1 WITH NO DATA", "CREATE TEMPORARY TABLE t AS SELECT 1"), (.postgresql, "CREATE TABLE t (a, b) AS VALUES (1, 2)", "CREATE TABLE t (a , b ) AS VALUES (1, 2)"),
    (.postgresql, "CREATE UNLOGGED TABLE t (a INT) PARTITION BY RANGE (a)", "CREATE TABLE t (a INT)"), (.postgresql, "CREATE TABLE t PARTITION OF a.b FOR VALUES FROM ('1') TO (MAXVALUE)", "CREATE TABLE t LIKE a.b"),
    (.postgresql, "CREATE TABLE t AS WITH a AS (SELECT 1) SELECT 2", "CREATE TABLE t AS WITH a AS (SELECT 1) SELECT 2"), (.postgresql, "CREATE TABLE t AS (SELECT 1) UNION SELECT 2 WITH DATA", "CREATE TABLE t AS (SELECT 1) UNION SELECT 2"),
    (.sqlite, "CREATE TABLE t (a INT, like INT, b INT)", "CREATE TABLE t (a INT, like INT, b INT)"), (.sqlite, "CREATE TABLE like (like)", "CREATE TABLE like (like )"),
    (.sqlite, "CREATE TABLE t (a INT) WITHOUT ROWID, STRICT", "CREATE TABLE t (a INT)"), (.sqlite, "CREATE VIRTUAL TABLE t USING fts4(a TEXT)", "CREATE TABLE t ()"), (.sqlite, "CREATE VIRTUAL TABLE t USING fts5(a, b, content='c')", "CREATE TABLE t ()"),
    (.sqlServer, "CREATE TABLE [dbo].[t] ([a] [int]) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]\nWITH (DATA_COMPRESSION = PAGE)", "CREATE TABLE dbo.t (a INT)"),
    (.oracle, #"CREATE TABLE "A"."T" ("B" DATE) SEGMENT CREATION IMMEDIATE PCTFREE 10 NOCOMPRESS LOGGING STORAGE(INITIAL 1) TABLESPACE "U" ENABLE ROW MOVEMENT"#, "CREATE TABLE A.T (B DATE)"),
    (.oracle, #"CREATE TABLE t (a CLOB) LOB ("A") STORE AS SECUREFILE "B" (TABLESPACE "U" ENABLE STORAGE IN ROW) XMLTYPE COLUMN c STORE AS BINARY XML"#, "CREATE TABLE t (a CLOB)"),
    (.oracle, "CREATE TABLE t LOB (a) STORE AS (TABLESPACE u) AS SELECT a FROM b", "CREATE TABLE t AS SELECT a FROM b"),
    (.oracle, "CREATE TABLE t (a u) NESTED TABLE a STORE AS b ((PRIMARY KEY (c) ENABLE) ORGANIZATION INDEX) RETURN AS VALUE", "CREATE TABLE t (a U)"),
    (.oracle, "CREATE GLOBAL TEMPORARY TABLE t (a DATE) ON COMMIT DELETE ROWS", "CREATE TEMPORARY TABLE t (a DATE)"), (.oracle, "CREATE TABLE t TABLESPACE u AS SELECT 1 FROM a", "CREATE TABLE t AS SELECT 1 FROM a"),
    (.ansi, "CREATE LOCAL TEMPORARY TABLE t (a DATE) ON COMMIT PRESERVE ROWS", "CREATE TEMPORARY TABLE t (a DATE)"),
    (.mysql, "CREATE TABLE t ENGINE InnoDB ROW_FORMAT COMPACT DEFAULT CHARSET utf8 SELECT 1 AS a", "CREATE TABLE t AS SELECT 1 AS a"),
    (.postgresql, "CREATE TABLE t () INHERITS (a)", "CREATE TABLE t LIKE a"), (.ansi, "CREATE TABLE t INHERITS (a)", "CREATE TABLE t LIKE a"),
    (.postgresql, "CREATE TABLE t ()", "CREATE TABLE t ()"), (.mysql, "CREATE TABLE t (KEY a (b), INDEX c (d))", "CREATE TABLE t (INDEX a (b), INDEX c (d))"),
    (.oracle, "CREATE TABLE t (a INT DEFAULT b NULL)", "CREATE TABLE t (a INT DEFAULT b)"),
    (.mysql, "CREATE TABLE t (a INT CONSTRAINT CHECK (a > 1))", "CREATE TABLE t (a INT CHECK ({a > 1}))"),
    (.mysql, "CREATE TABLE t (SELECT 1 AS a)", "CREATE TABLE t AS (SELECT 1 AS a)"), (.mysql, "CREATE TABLE t (a INT) (SELECT 1 AS a)", "CREATE TABLE t (a INT) AS (SELECT 1 AS a)"),
  ])
  func tables(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source + ";\nSELECT 1", dialect) == tree + "; SELECT 1")
  }

  @Test("AC 2.5: the next statement begins behind a table without a ';' too")
  func statementsBehindTables() {
    for dialect in Self.dialects {
      let isPart = dialect == .mysql // There, a query without `AS` belongs to the table.
      #expect(read("CREATE TABLE t (a INT)\nINSERT INTO t VALUES (1)", dialect) == "CREATE TABLE t (a INT); INSERT INTO t VALUES (1)")
      for query in ["SELECT 1", "WITH b AS (SELECT 1) SELECT 2"] {
        #expect(read("CREATE TABLE t (a INT)\n\(query)", dialect) == "CREATE TABLE t (a INT)\(isPart ? " AS" : ";") \(query)")
      }
    }
  }

  @Test("AC 3.1: one mistake in a table gives one error, and the other columns are read", arguments: [
    ("CREATE TABLE t (a INT NOT NULL\n  b TEXT, c INT)", "CREATE TABLE t (a INT NOT NULL, b TEXT, c INT)", "2:3 Expected ',' before 'b'"),
    ("CREATE TABLE t (a INT b TEXT, c INT)", "CREATE TABLE t (a INT, b TEXT, c INT)", "1:23 Expected ',' before 'b'"),
    ("CREATE TABLE t (a INT PRIMRY KEY, b INT)", "CREATE TABLE t (a INT, b INT)", "1:23 Unexpected 'PRIMRY'"),
    ("CREATE TABLE my table (a INT, b TEXT)", "CREATE TABLE my (a INT, b TEXT)", "1:17 Unexpected 'table'"),
    ("CREATE TABLE my + (a INT)", "CREATE TABLE my (a INT)", "1:17 Unexpected '+'"), ("CREATE TABLE my 5", "CREATE TABLE my (); ERROR(5)", "1:17 Expected '(' before '5'"),
    ("CREATE VIEW my view AS SELECT 1", "CREATE VIEW my AS SELECT 1", "1:16 Unexpected 'view'"), ("CREATE VIEW my + AS SELECT 1", "CREATE VIEW my AS SELECT 1", "1:16 Unexpected '+'"),
    ("CREATE INDEX my index ON t (a)", "CREATE INDEX my ON t (a)", "1:17 Unexpected 'index'"), ("CREATE INDEX my 5 ON t (a)", "CREATE INDEX my ON t (a)", "1:17 Unexpected '5'"),
    ("CREATE VIEW my-view AS SELECT 1", "CREATE VIEW my AS SELECT 1", "1:15 Unexpected '-'"), ("CREATE DATABASE my-db", "CREATE SCHEMA my; ERROR(- db)", "1:19 Unexpected '-'"),
    ("CREATE TABLE t IF NOT EXISTS (a INT)", "CREATE TABLE IF NOT EXISTS t (a INT)", "1:16 Unexpected 'IF'"), ("CREATE SCHEMA a IF NOT EXISTS", "CREATE SCHEMA IF NOT EXISTS a", "1:17 Unexpected 'IF'"),
    ("CREATE VIEW v IF NOT EXISTS AS SELECT 1", "CREATE VIEW IF NOT EXISTS v AS SELECT 1", "1:15 Unexpected 'IF'"), ("CREATE TRIGGER r IF NOT EXISTS AFTER INSERT ON t BEGIN SELECT 1 END", "CREATE TRIGGER r RAW(AFTER INSERT ON t BEGIN SELECT 1 END)", "1:18 Unexpected 'IF'"),
    ("CREATE INDEX i IF NOT EXISTS ON t (a)", "CREATE INDEX IF NOT EXISTS i ON t (a)", "1:16 Unexpected 'IF'"), ("CREATE INDEX i ON t (a), u (b)", "CREATE INDEX i ON t (a); ERROR(, u ( b ))", "1:24 Unexpected ','"),
    ("CREATE TABLE t (a DECIMAL(5)), b INT)", "CREATE TABLE t (a DECIMAL(5)); ERROR(, b INT ))", "1:30 Unexpected ','"), ("CREATE TABLE t (a INT) (b INT)", "CREATE TABLE t (a INT); ERROR(( b INT ))", "1:24 Unexpected '('"),
    ("CREATE TABLE t (a INT NOT NUL, b INT)", "CREATE TABLE t (a INT, b INT)", "1:27 Expected 'NULL' before 'NUL'"),
    ("CREATE TABLE t (a INT, PRIMARY KEY (a)\n  FOREIGN KEY (a) REFERENCES b (c))", "CREATE TABLE t (a INT, PRIMARY KEY (a), FOREIGN KEY (a) REFERENCES b (c))", "2:3 Expected ',' before 'FOREIGN'"),
    ("CREATE TABLE t (a INT, PRIMARY KEY (a) CHECK (a > 1))", "CREATE TABLE t (a INT, PRIMARY KEY (a), CHECK ({a > 1}))", "1:40 Expected ',' before 'CHECK'"),
    ("CREATE TABLE t (a INT, b INT, PRIMARY KEY (a b), UNIQUE (b))", "CREATE TABLE t (a INT, b INT, PRIMARY KEY (a), UNIQUE (b))", "1:46 Expected ')' before 'b'"),
    ("CREATE TABLE t (a INT, NOT NULL, b INT)", "CREATE TABLE t (a INT, b INT, NOT NULL)", "1:32 Expected a column name before ','"),
    ("CREATE TABLE t (a INT, , b INT)", "CREATE TABLE t (a INT, b INT)", "1:24 Expected a column name before ','"),
    ("CREATE TABLE t (a INT, 1 INT, b INT)", "CREATE TABLE t (a INT, b INT)", "1:24 Expected a column name before '1'"),
    ("CREATE TABLE t (a INT, b INT", "CREATE TABLE t (a INT, b INT)", "1:29 Expected ')'"), ("CREATE TABLE t", "CREATE TABLE t ()", "1:15 Expected '('"),
    ("CREATE TABLE t; SELECT 1", "CREATE TABLE t (); SELECT 1", "1:15 Expected '(' before ';'"), ("CREATE TABLE (a INT)", "ERROR(CREATE TABLE ( a INT ))", "1:14 Expected a table name before '('"),
    ("CREATE TABLE t (a INT))", "CREATE TABLE t (a INT); ERROR())", "1:23 Unexpected ')'"), ("CREATE TABLE t (a INT DEFAULT, b INT)", "CREATE TABLE t (a INT DEFAULT , b INT)", "1:30 Expected an expression before ','"),
    ("CREATE TABLE t (a INT REFERENCES b (c) ON DELETE FOO, d INT)", "CREATE TABLE t (a INT REFERENCES b (c), d INT)", "1:50 Expected an action before 'FOO'"),
    ("CREATE TABLE t (a INT GENERATED ALWAYS, d INT)", "CREATE TABLE t (a INT, d INT)", "1:39 Expected 'AS' before ','"), ("CREATE TABEL t (a INT)", "ERROR(CREATE TABEL t ( a INT ))", "1:8 Unexpected 'TABEL'"),
    ("CREATE TABLE t (a INT) AS", "CREATE TABLE t (a INT)", "1:26 Expected a query"), ("CREATE TABLE t (KEY i)", "CREATE TABLE t (KEY I)", ""),
    ("CREATE TABLE t (a INT) INHERITS b", "CREATE TABLE t (a INT) LIKE b", "1:33 Expected '(' before 'b'"), ("CREATE TABLE t a)", "CREATE TABLE t (); ERROR())", "1:17 Unexpected ')'"),
    ("CREATE TABLE t (a INT UNIQUE (a), b INT)", "CREATE TABLE t (a INT, b INT, UNIQUE (a))", "1:23 Expected ',' before 'UNIQUE'"),
    ("CREATE TABLE t (a INT PRIMARY KEY (a), b INT)", "CREATE TABLE t (a INT, b INT, PRIMARY KEY (a))", "1:23 Expected ',' before 'PRIMARY'"),
    ("CREATE TABLE t (a INT CONSTRAINT b UNIQUE CLUSTERED (a), b INT)", "CREATE TABLE t (a INT, b INT, UNIQUE (a))", "1:23 Expected ',' before 'CONSTRAINT'"),
    ("CREATE TABLE t (a INT CONSTRAINT b FOREIGN KEY (a) REFERENCES c, b INT)", "CREATE TABLE t (a INT, b INT, FOREIGN KEY (a) REFERENCES c)", "1:23 Expected ',' before 'CONSTRAINT'"),
    ("CREATE TABLE t (a INT DEFAULT ON 1)", "CREATE TABLE t (a INT DEFAULT 1)", "1:34 Expected 'NULL' before '1'"),
    ("CREATE TABLE t (a INT GENERATED BY DEFAULT ON x AS IDENTITY)", "CREATE TABLE t (a INT)", "1:47 Expected 'NULL' before 'x'"),
    ("CREATE TABLE t (a INT, FOERIGN KEY (a) REFERENCES b (c), d INT)", "CREATE TABLE t (a INT, d INT)", "1:24 Expected a constraint before 'FOERIGN'"),
    ("CREATE TABLE t (a INT, PRIMARY KY (a), FOREIGN KEY (a) REFERENCES b)", "CREATE TABLE t (a INT, PRIMARY KEY (a), FOREIGN KEY (a) REFERENCES b)", "1:32 Expected 'KEY' before 'KY'"),
    ("CREATE TABLE t (a INT, FOREIGN EKY (a) REFERENCES b)", "CREATE TABLE t (a INT, FOREIGN KEY (a) REFERENCES b)", "1:32 Expected 'KEY' before 'EKY'"),
    ("CREATE TABLE t (a INT, ! KEY (a), b INT)", "CREATE TABLE t (a INT, b INT)", "1:24 Expected a column name before '!'"),
    ("CREATE TABLE t (a INT, CONSTRAINT vacuum KEY (a) REFERENCES b, c INT)", "CREATE TABLE t (a INT, c INT, INDEX (a))", "1:50 Unexpected 'REFERENCES'"),
    ("CREATE TABLE t (a INT, CONSTRAINT b PRIMARY (a))", "CREATE TABLE t (a INT, PRIMARY KEY (a))", "1:45 Expected 'KEY' before '('"),
    ("CREATE TABLE t (a INT) TABLESPACE b ] c", "CREATE TABLE t (a INT); ERROR(] c)", "1:37 Unexpected ']'"), ("CREATE TABLE t (a INT) TABLESPACE b # c", "CREATE TABLE t (a INT); ERROR(# c)", "1:37 Unexpected '#'"),
    ("CREATE TABLE t (a INT) ]", "CREATE TABLE t (a INT); ERROR(])", "1:24 Unexpected ']'"), ("CREATE TABLE t (a INT) #", "CREATE TABLE t (a INT); ERROR(#)", "1:24 Unexpected '#'"),
    ("CREATE TABLE t (a INT\nSELECT 1", "CREATE TABLE t (a INT); SELECT 1", "2:1 Expected ')' before 'SELECT'"),
    ("CREATE TABLE t (a INT\nINSERT INTO t VALUES (1)", "CREATE TABLE t (a INT); INSERT INTO t VALUES (1)", "2:1 Expected ')' before 'INSERT'"),
  ])
  func mistakesInTables(source: String, tree: String, message: String) {
    #expect(read(source) == tree + (message.isEmpty ? "" : " !! " + message))
  }

  @Test("AC 3.1: a computed value needs parentheses, except in SQL Server", arguments: [SqlDialect.mysql, .postgresql, .sqlite, .oracle])
  func valuesWithoutParentheses(dialect: SqlDialect) {
    let tree = "CREATE TABLE t (a INT AS ({b + 1}), d INT) !! 1:43 Expected '(' before 'b'"
    #expect(read("CREATE TABLE t (a INT GENERATED ALWAYS AS b + 1, d INT)", dialect) == tree)
  }

  @Test("AC 3.1: a missing comma between the columns of an index, where no second word can stand behind one")
  func operatorClasses() {
    for dialect in Self.dialects {
      let message = [.ansi, .postgresql].contains(dialect) ? "" : " !! 1:24 Expected ')' before 'b'"
      #expect(read("CREATE INDEX i ON t (a b)", dialect) == "CREATE INDEX i ON t (a)" + message)
    }
  }

  @Test("AC 3.1: a name of two words before columns that have no type (SQLite)")
  func columnsBehindTwoWords() {
    #expect(read("CREATE TABLE my table (a, b PRIMARY KEY)", .sqlite) == "CREATE TABLE my (a , b  PRIMARY KEY) !! 1:17 Unexpected 'table'")
    #expect(read("CREATE TABLE t AS (SELECT 1)", .sqlite) == "CREATE TABLE t AS (SELECT 1)")
  }

  @Test("AC 3.1: a type without a name is no type (SQLite)")
  func emptyTypes() {
    #expect(read("CREATE TABLE t (a (10), b INT)", .sqlite) == "CREATE TABLE t (a , b INT) !! 1:19 Unexpected '('")
    #expect(read("ALTER TABLE t ADD a (10)", .sqlite) == "ALTER TABLE t ADD COLUMN a ; ERROR(( 10 )) !! 1:21 Unexpected '('")
    #expect(read(#"CREATE TABLE t (a "", b "(", c [](10) NOT NULL)"#, .sqlite) == "CREATE TABLE t (a , b (, c (10) NOT NULL)")
  }

  @Test("AC 2.1: SQLite needs no ',' between the constraints of a table")
  func constraintsWithoutComma() {
    #expect(read("CREATE TABLE t (a INT, PRIMARY KEY (a) CHECK (a > 1)\nUNIQUE (a))", .sqlite) == "CREATE TABLE t (a INT, PRIMARY KEY (a), CHECK ({a > 1}), UNIQUE (a))")
  }

  // MARK: - Views, indexes and schemas

  @Test("AC 2.1: CREATE VIEW has the options of each dialect", arguments: [
    (SqlDialect.mysql, "CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v` AS select 1 AS `a`", "CREATE VIEW v AS SELECT 1 AS a"),
    (.mysql, "CREATE OR REPLACE DEFINER = 'a'@'%' VIEW v AS SELECT 1 FROM b WITH CASCADED CHECK OPTION", "CREATE VIEW v AS SELECT 1 FROM b"),
    (.mysql, "CREATE DEFINER = CURRENT_USER() SQL SECURITY INVOKER VIEW v AS SELECT 1", "CREATE VIEW v AS SELECT 1"), (.mysql, "CREATE DEFINER=root VIEW v AS SELECT 1", "CREATE VIEW v AS SELECT 1"),
    (.oracle, "CREATE MATERIALIZED VIEW v CACHE AS SELECT 1 FROM a", "CREATE MATERIALIZED VIEW v AS SELECT 1 FROM a"),
    (.postgresql, "CREATE MATERIALIZED VIEW IF NOT EXISTS v AS SELECT 1 FROM a WITH NO DATA", "CREATE MATERIALIZED VIEW IF NOT EXISTS v AS SELECT 1 FROM a"),
    (.postgresql, "CREATE MATERIALIZED VIEW v (a) USING heap WITH (fillfactor=70) TABLESPACE b AS SELECT 1\nWITH DATA", "CREATE MATERIALIZED VIEW v (a) AS SELECT 1"),
    (.postgresql, "CREATE OR REPLACE TEMP RECURSIVE VIEW v (a, b) WITH (security_barrier=true) AS SELECT 1, 2\nWITH LOCAL CHECK OPTION", "CREATE TEMPORARY VIEW v (a, b) AS SELECT 1, 2"),
    (.postgresql, "CREATE VIEW v AS (SELECT 1) UNION VALUES (2)", "CREATE VIEW v AS (SELECT 1) UNION VALUES (2)"),
    (.sqlite, "CREATE TEMP VIEW IF NOT EXISTS v AS SELECT 1", "CREATE TEMPORARY VIEW IF NOT EXISTS v AS SELECT 1"),
    (.sqlServer, "CREATE OR ALTER VIEW [dbo].[v] WITH SCHEMABINDING, ENCRYPTION AS SELECT 1 AS a WITH CHECK OPTION", "CREATE VIEW dbo.v AS SELECT 1 AS a"),
    (.oracle, #"CREATE OR REPLACE FORCE EDITIONABLE VIEW "HR"."V" ("A", "B") AS SELECT 1, 2 FROM dual WITH READ ONLY"#, "CREATE VIEW HR.V (A, B) AS SELECT 1, 2 FROM dual"),
    (.oracle, "CREATE OR REPLACE NO FORCE NONEDITIONABLE VIEW v AS SELECT 1 FROM a WITH CHECK OPTION CONSTRAINT b", "CREATE VIEW v AS SELECT 1 FROM a"),
    (.oracle, "CREATE MATERIALIZED VIEW v BUILD IMMEDIATE REFRESH FAST ON COMMIT ENABLE QUERY REWRITE AS SELECT 1 FROM a", "CREATE MATERIALIZED VIEW v AS SELECT 1 FROM a"),
    (.ansi, "CREATE VIEW v (a, b) AS WITH c AS (SELECT 1, 2) SELECT * FROM c", "CREATE VIEW v (a, b) AS WITH c AS (SELECT 1, 2) SELECT * FROM c"),
    (.mysql, "CREATE DATABASE IF NOT EXISTS a DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci", "CREATE SCHEMA IF NOT EXISTS a"),
    (.postgresql, "CREATE SCHEMA IF NOT EXISTS a AUTHORIZATION b", "CREATE SCHEMA IF NOT EXISTS a"), (.postgresql, "CREATE SCHEMA AUTHORIZATION a", "CREATE SCHEMA a"),
    (.postgresql, "CREATE DATABASE a\n    WITH\n    OWNER = b\n    ENCODING = 'UTF8'\n    IS_TEMPLATE = False", "CREATE SCHEMA a"), (.sqlServer, "CREATE SCHEMA [a] AUTHORIZATION [dbo]", "CREATE SCHEMA a"),
    (.sqlServer, "CREATE DATABASE [a] CONTAINMENT = NONE ON PRIMARY\n(NAME = N'b', SIZE = 8192KB)\n LOG ON (NAME = N'c')\n WITH CATALOG_COLLATION = DATABASE_DEFAULT, LEDGER = OFF", "CREATE SCHEMA a"),
  ])
  func views(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source + "\nCREATE VIEW w AS SELECT 2", dialect) == tree + "; CREATE VIEW w AS SELECT 2")
  }

  @Test("AC 2.1: CREATE INDEX has the options of each dialect", arguments: [
    (SqlDialect.mysql, "CREATE UNIQUE INDEX i USING BTREE ON t (a(10), b DESC) COMMENT 'x' ALGORITHM=INPLACE LOCK=NONE", "CREATE UNIQUE INDEX i ON t USING BTREE (a, b DESC)"),
    (.mysql, "CREATE FULLTEXT INDEX i ON t (a) WITH PARSER ngram", "CREATE INDEX i ON t USING FULLTEXT (a)"), (.mysql, "CREATE SPATIAL INDEX i ON t (a)", "CREATE INDEX i ON t USING SPATIAL (a)"),
    (.mysql, "CREATE INDEX i ON t (a) USING HASH", "CREATE INDEX i ON t USING HASH (a)"), (.mysql, "CREATE INDEX i ON t ((a + b), (lower(c)))", "CREATE INDEX i ON t (({a + b}), (LOWER(c)))"),
    (.postgresql, "CREATE INDEX i ON a.b USING btree (name)", "CREATE INDEX i ON a.b USING BTREE (name)"), (.postgresql, "CREATE INDEX ON a (b)", "CREATE INDEX  ON a (b)"),
    (.postgresql, "CREATE INDEX CONCURRENTLY ON ONLY a (b)", "CREATE INDEX  ON a (b)"), (.postgresql, "CREATE INDEX concurrently ON a (b)", "CREATE INDEX  ON a (b)"),
    (.postgresql, "CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS i ON ONLY a.b USING btree (lower((c)::text), d DESC NULLS LAST) INCLUDE (e, f) NULLS NOT DISTINCT WITH (fillfactor='70') TABLESPACE g WHERE (h IS NOT NULL)",
      "CREATE UNIQUE INDEX IF NOT EXISTS i ON a.b USING BTREE (LOWER(CAST((c) AS TEXT)), d DESC NULLS LAST) INCLUDE (e, f) WHERE ({h IS NOT NULL})"),
    (.postgresql, #"CREATE INDEX i ON a USING gin (b public.gin_trgm_ops, c jsonb_path_ops, (d || e) text_pattern_ops DESC, f COLLATE "C", g x_ops(siglen=32))"#,
      "CREATE INDEX i ON a USING GIN (b, c, ({d || e}) DESC, {f COLLATE C}, g)"),
    (.sqlite, "CREATE INDEX IF NOT EXISTS main.i ON a (b COLLATE NOCASE ASC, c || d) WHERE e IS NOT NULL", "CREATE INDEX IF NOT EXISTS main.i ON a ({b COLLATE NOCASE} ASC, {c || d}) WHERE {e IS NOT NULL}"),
    (.sqlite, "CREATE INDEX i ON a (for + 1, end COLLATE NOCASE, (asc || b) DESC, (desc), (end))", "CREATE INDEX i ON a ({for + 1}, {end COLLATE NOCASE}, ({asc || b}) DESC, (desc), (end))"),
    (.sqlServer, "CREATE UNIQUE NONCLUSTERED INDEX [i] ON [dbo].[a] ([b] ASC) INCLUDE([c]) WHERE ([b] IS NOT NULL) WITH (PAD_INDEX = OFF) ON [PRIMARY]",
      "CREATE UNIQUE INDEX i ON dbo.a USING NONCLUSTERED (b ASC) INCLUDE (c) WHERE ({b IS NOT NULL})"),
    (.sqlServer, "CREATE CLUSTERED COLUMNSTORE INDEX i ON a WITH (DROP_EXISTING = OFF)", "CREATE INDEX i ON a USING CLUSTERED COLUMNSTORE ()"),
    (.oracle, #"CREATE UNIQUE INDEX "A"."I" ON "A"."B" ("C", UPPER("D")) PCTFREE 10 STORAGE(INITIAL 1) TABLESPACE "E" PARALLEL 4"#, "CREATE UNIQUE INDEX A.I ON A.B (C, UPPER(D))"),
    (.oracle, "CREATE BITMAP INDEX i ON a (b) LOCAL (PARTITION c TABLESPACE d, PARTITION e)", "CREATE INDEX i ON a USING BITMAP (b)"), (.ansi, "CREATE INDEX i ON a (key, order ASC)", "CREATE INDEX i ON a (key, order ASC)"),
    (.ansi, "CREATE INDEX i ON ONLY a (b)", "CREATE INDEX i ON a (b)"), (.ansi, "CREATE INDEX i ON only (b)", "CREATE INDEX i ON only (b)"), (.mysql, "CREATE INDEX i ON only (b)", "CREATE INDEX i ON only (b)"),
    (.sqlServer, "CREATE NONCLUSTERED COLUMNSTORE INDEX i ON t (a, b)", "CREATE INDEX i ON t USING NONCLUSTERED COLUMNSTORE (a, b)"),
  ])
  func indexes(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source + "\nCREATE INDEX j ON b (c)", dialect) == tree + "; CREATE INDEX j ON b (c)")
  }

  @Test("AC 2.1: in the columns of an index, what is no column has its text")
  func columnsOfIndexes() throws {
    let result = SqlParser(dialect: .postgresql).parse(#"CREATE INDEX i ON t (lower( "a" ), b, c COLLATE "C" DESC, (d+1))"#)
    guard case .createIndex(let node) = try #require(result.statements.first) else { Issue.record("no index"); return }
    #expect(node.columns == [#"lower( "a" )"#, "b", "c", "(d+1)"])
    #expect(node.parts.map(\.direction) == [nil, nil, .desc, nil])
  }

  // MARK: - DROP, TRUNCATE, ALTER

  @Test("AC 2.1: DROP and TRUNCATE have the options of each dialect", arguments: [
    (SqlDialect.ansi, "DROP TABLE a, b.c CASCADE", "DROP TABLE a, b.c CASCADE"), (.ansi, "DROP TABLE a RESTRICT", "DROP TABLE a"), (.ansi, "DROP SCHEMA a CASCADE", "DROP SCHEMA a CASCADE"),
    (.mysql, "DROP TEMPORARY TABLE IF EXISTS a, b", "DROP TABLE IF EXISTS a, b"), (.mysql, "DROP INDEX i ON t ALGORITHM = INPLACE LOCK = NONE", "DROP INDEX i ON t"),
    (.mysql, "DROP DATABASE IF EXISTS a", "DROP SCHEMA IF EXISTS a"), (.postgresql, "DROP INDEX CONCURRENTLY IF EXISTS i, j", "DROP INDEX IF EXISTS i, j"),
    (.postgresql, "DROP MATERIALIZED VIEW IF EXISTS a, b CASCADE", "DROP VIEW IF EXISTS a, b CASCADE"), (.postgresql, "DROP DATABASE IF EXISTS a WITH (FORCE)", "DROP SCHEMA IF EXISTS a"),
    (.sqlServer, "DROP INDEX [i] ON [dbo].[t] WITH (ONLINE = OFF)", "DROP INDEX i ON dbo.t"), (.sqlServer, "DROP INDEX i ON t, j ON t", "DROP INDEX i, j ON t"),
    (.sqlServer, "DROP VIEW [dbo].[a], [dbo].[b]", "DROP VIEW dbo.a, dbo.b"), (.oracle, "DROP TABLE a CASCADE CONSTRAINTS PURGE", "DROP TABLE a CASCADE"), (.oracle, "DROP TABLE a PURGE", "DROP TABLE a"),
    (.mysql, "TRUNCATE a", "TRUNCATE TABLE a"), (.postgresql, "TRUNCATE TABLE ONLY a, b.c RESTART IDENTITY CASCADE", "TRUNCATE TABLE a, b.c"), (.postgresql, "TRUNCATE only", "TRUNCATE TABLE only"),
    (.sqlServer, "TRUNCATE TABLE a WITH (PARTITIONS (1 TO 5))", "TRUNCATE TABLE a"), (.oracle, "TRUNCATE TABLE a DROP STORAGE", "TRUNCATE TABLE a"),
    (.mysql, "DROP TABLE concurrently", "DROP TABLE concurrently"), (.ansi, "DROP VIEW if", "DROP VIEW if"),
  ])
  func drops(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source + "\nDROP TABLE z", dialect) == tree + "; DROP TABLE z")
  }

  @Test("AC 2.1: ALTER TABLE has the actions of each dialect", arguments: [
    (SqlDialect.mysql, "ADD COLUMN b INT NOT NULL AFTER c, ADD INDEX i (b), ADD UNIQUE u (c), ADD PRIMARY KEY (a)", "ADD COLUMN b INT NOT NULL, ADD INDEX i (b), ADD UNIQUE (c), ADD PRIMARY KEY (a)"),
    (.mysql, "DROP COLUMN d, DROP INDEX i, DROP KEY j, DROP PRIMARY KEY, DROP FOREIGN KEY k, DROP CHECK l, DROP m", "DROP COLUMN d, DROP INDEX i, DROP KEY j, DROP PRIMARY KEY, DROP CONSTRAINT k, DROP CONSTRAINT l, DROP COLUMN m"),
    (.mysql, "CHANGE e f VARCHAR(10) NOT NULL, CHANGE COLUMN `g` `g` INT FIRST, MODIFY h INT", "RENAME COLUMN e TO f, MODIFY COLUMN f VARCHAR(10) NOT NULL, MODIFY COLUMN g INT, MODIFY COLUMN h INT"),
    (.mysql, "ADD (b int, c text), RENAME COLUMN d TO e, RENAME INDEX i TO j, RENAME AS k", "ADD COLUMN b INT, ADD COLUMN c TEXT, RENAME COLUMN d TO e, RENAME INDEX i TO j, RENAME TO k"),
    (.mysql, "ENGINE=InnoDB, AUTO_INCREMENT = 5, COMMENT 'x', DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_bin", "ENGINE=InnoDB, AUTO_INCREMENT = 5, COMMENT 'x', DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_bin"),
    (.mysql, "CONVERT TO CHARACTER SET utf8mb4, ALGORITHM=INPLACE, LOCK=NONE, ORDER BY a", "CONVERT TO CHARACTER SET utf8mb4, ALGORITHM=INPLACE, LOCK=NONE, ORDER BY a"),
    (.mysql, "DISABLE KEYS", "DISABLE KEYS"), (.mysql, "DROP PARTITION p, TRUNCATE PARTITION q", "DROP PARTITION p, TRUNCATE PARTITION q"), (.mysql, "ADD PARTITION (PARTITION p VALUES IN (1, 2))", "ADD PARTITION (PARTITION p VALUES IN (1, 2))"),
    (.mysql, "ALTER INDEX i INVISIBLE, ALTER b SET DEFAULT 5, ALTER c DROP DEFAULT", "ALTER INDEX i INVISIBLE, MODIFY COLUMN b  DEFAULT 5, ALTER c DROP DEFAULT"),
    (.postgresql, "OWNER TO b", "OWNER TO b"), (.postgresql, "ALTER COLUMN id SET DEFAULT nextval('b.s'::regclass)", "MODIFY COLUMN id  DEFAULT NEXTVAL(CAST('b.s' AS REGCLASS))"),
    (.postgresql, "ADD CONSTRAINT x FOREIGN KEY (b) REFERENCES c.d(id) ON DELETE CASCADE NOT VALID", "ADD FOREIGN KEY (b) REFERENCES c.d (id) ON DELETE CASCADE"),
    (.postgresql, "ALTER COLUMN b TYPE bigint USING (b::bigint + 1), ALTER c SET DATA TYPE varchar(5) COLLATE d", "MODIFY COLUMN b BIGINT, MODIFY COLUMN c VARCHAR(5) COLLATE d"),
    (.postgresql, "ALTER COLUMN b SET NOT NULL, ALTER c DROP NOT NULL, ALTER COLUMN d SET STATISTICS 5", "MODIFY COLUMN b  NOT NULL, ALTER c DROP NOT NULL, ALTER COLUMN d SET STATISTICS 5"),
    (.postgresql, "ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (SEQUENCE NAME s START WITH 1)", "MODIFY COLUMN id  AUTO_INCREMENT"),
    (.postgresql, "ADD COLUMN IF NOT EXISTS e int, DROP COLUMN IF EXISTS f CASCADE, DROP CONSTRAINT IF EXISTS g RESTRICT", "ADD COLUMN e INT, DROP COLUMN f, DROP CONSTRAINT g"),
    (.postgresql, "SET (x = 1, y = 2), SET SCHEMA b, ENABLE ROW LEVEL SECURITY, VALIDATE CONSTRAINT c", "SET (x = 1, y = 2), SET SCHEMA b, ENABLE ROW LEVEL SECURITY, VALIDATE CONSTRAINT c"),
    (.postgresql, "ALTER a\nSET (n_distinct = 5), OWNER TO b", "ALTER a SET (n_distinct = 5), OWNER TO b"),
    (.postgresql, "RENAME CONSTRAINT b TO c", "RENAME CONSTRAINT b TO c"), (.postgresql, "RENAME b TO c", "RENAME COLUMN b TO c"),
    (.postgresql, "ATTACH PARTITION b.c FOR VALUES FROM ('1') TO ('2')", "ATTACH PARTITION b.c FOR VALUES FROM ('1') TO ('2')"), (.postgresql, "REPLICA IDENTITY FULL", "REPLICA IDENTITY FULL"),
    (.sqlite, "ADD b TEXT REFERENCES c(d)", "ADD COLUMN b TEXT REFERENCES c (d)"), (.sqlite, "DROP b", "DROP COLUMN b"), (.sqlite, "RENAME TO b", "RENAME TO b"),
    (.sqlServer, "ADD  CONSTRAINT [x]  DEFAULT (getdate()) FOR [b]", "ADD DEFAULT (GETDATE()) FOR b"), (.sqlServer, "ADD DEFAULT 1 + 2 FOR b WITH VALUES", "ADD DEFAULT {1 + 2} FOR b"),
    (.sqlServer, " WITH CHECK ADD  CONSTRAINT [x] FOREIGN KEY([b])\nREFERENCES [c].[d] ([e])\nON DELETE CASCADE", "ADD FOREIGN KEY (b) REFERENCES c.d (e) ON DELETE CASCADE"),
    (.sqlServer, "CHECK CONSTRAINT [x]", "CHECK CONSTRAINT [x]"), (.sqlServer, "NOCHECK CONSTRAINT ALL", "NOCHECK CONSTRAINT ALL"), (.sqlServer, "ALTER COLUMN b varchar(10) NOT NULL", "MODIFY COLUMN b VARCHAR(10) NOT NULL"),
    (.sqlServer, "ADD b int, c varchar(10) NOT NULL, CONSTRAINT d UNIQUE (b)", "ADD COLUMN b INT, ADD COLUMN c VARCHAR(10) NOT NULL, ADD UNIQUE (b)"),
    (.sqlServer, "DROP COLUMN b, c, CONSTRAINT d", "DROP COLUMN b, DROP COLUMN c, DROP CONSTRAINT d"), (.sqlServer, "DROP CONSTRAINT IF EXISTS b, c, COLUMN d", "DROP CONSTRAINT b, DROP CONSTRAINT c, DROP COLUMN d"),
    (.sqlServer, "ADD b int, comment varchar(10) NOT NULL, change int", "ADD COLUMN b INT, ADD COLUMN comment VARCHAR(10) NOT NULL, ADD COLUMN change INT"),
    (.sqlServer, "DROP COLUMN b, owner", "DROP COLUMN b, DROP COLUMN owner"),
    (.postgresql, "ALTER index TYPE text, ALTER index SET DEFAULT 1", "MODIFY COLUMN index TEXT, MODIFY COLUMN index  DEFAULT 1"),
    (.sqlServer, "SWITCH PARTITION 1 TO b", "SWITCH PARTITION 1 TO b"), (.sqlServer, "ALTER COLUMN b ADD PERSISTED", "ALTER COLUMN b ADD PERSISTED"), (.sqlServer, "SET (LOCK_ESCALATION = AUTO)", "SET (LOCK_ESCALATION = AUTO)"),
    (.oracle, "ADD (b NUMBER, c DATE)", "ADD COLUMN b NUMBER, ADD COLUMN c DATE"), (.oracle, "MODIFY (b NUMBER NOT NULL, c DEFAULT 1)", "MODIFY COLUMN b NUMBER NOT NULL, MODIFY COLUMN c  DEFAULT 1"),
    (.ansi, "DROP CONSTRAINT b.c", "DROP CONSTRAINT b.c"),
    (.oracle, "ADD CONSTRAINT x PRIMARY KEY (b) USING INDEX ENABLE", "ADD PRIMARY KEY (b)"), (.oracle, "ADD (CONSTRAINT x CHECK (b > 0))", "ADD CHECK ({b > 0})"), (.oracle, "DROP CONSTRAINT x CASCADE", "DROP CONSTRAINT x"),
    (.oracle, "DROP UNIQUE (b, c) CASCADE", "DROP UNIQUE (b, c) CASCADE"), (.oracle, "DROP UNUSED COLUMNS", "DROP UNUSED COLUMNS"), (.oracle, "DROP SUPPLEMENTAL LOG GROUP b", "DROP SUPPLEMENTAL LOG GROUP b"),
    (.sqlServer, "DROP PERIOD FOR SYSTEM_TIME", "DROP PERIOD FOR SYSTEM_TIME"), (.sqlServer, "DROP COLUMN period, unused", "DROP COLUMN period, DROP COLUMN unused"),
    (.oracle, "DROP CONSTRAINT b KEEP INDEX ONLINE", "DROP CONSTRAINT b"), (.oracle, "DROP (b) INVALIDATE CHECKPOINT 100", "DROP COLUMN b"),
    (.oracle, "DROP CONSTRAINT b CASCADE DROP CONSTRAINT c DROP PRIMARY KEY DROP UNIQUE (d)", "DROP CONSTRAINT b, DROP CONSTRAINT c, DROP PRIMARY KEY, DROP UNIQUE (d)"),
    (.oracle, "ADD (b INT) DROP COLUMN c DROP (d) ADD e INT", "ADD COLUMN b INT, DROP COLUMN c, DROP COLUMN d, ADD COLUMN e INT"),
    (.oracle, "DROP (b, c)", "DROP COLUMN b, DROP COLUMN c"), (.oracle, "DROP COLUMN b CASCADE CONSTRAINTS", "DROP COLUMN b"), (.oracle, "MODIFY b NOT NULL", "MODIFY COLUMN b  NOT NULL"),
    (.oracle, "MODIFY CONSTRAINT x DISABLE", "MODIFY CONSTRAINT x DISABLE"), (.oracle, "MODIFY PRIMARY KEY DISABLE CASCADE", "MODIFY PRIMARY KEY DISABLE CASCADE"), (.oracle, "MODIFY UNIQUE (b) ENABLE", "MODIFY UNIQUE (b) ENABLE"),
    (.oracle, "ADD b NUMBER(2,2) CHECK (b < 9) ADD c DATE", "ADD COLUMN b NUMBER(2,2) CHECK ({b < 9}), ADD COLUMN c DATE"), (.oracle, "MOVE TABLESPACE b", "MOVE TABLESPACE b"), (.oracle, "ENABLE CONSTRAINT b", "ENABLE CONSTRAINT b"),
    (.sqlServer, "ALTER COLUMN b data", "MODIFY COLUMN b DATA"), (.sqlServer, "ALTER COLUMN b type NOT NULL", "MODIFY COLUMN b TYPE NOT NULL"),
    (.mysql, "TRUNCATE PARTITION b, FORCE", "TRUNCATE PARTITION b, FORCE"), (.postgresql, "ALTER COLUMN b RESTART", "ALTER COLUMN b RESTART"),
    (.mysql, "RENAME key TO b", "RENAME COLUMN key TO b"), (.mysql, "RENAME b", "RENAME TO b"), (.mysql, "RENAME TO column", "RENAME TO column"),
    (.mysql, "RENAME AS column", "RENAME TO column"), (.mysql, "ALTER index", "ALTER index"), (.mysql, "ADD b INT, ENGINE = c", "ADD COLUMN b INT, ENGINE = c"),
    (.oracle, "MODIFY (default INT)", "MODIFY COLUMN default INT"), (.mysql, "MODIFY key INT", "MODIFY COLUMN key INT"),
  ])
  func alterations(dialect: SqlDialect, actions: String, tree: String) {
    #expect(read("ALTER TABLE a \(actions)", dialect) == "ALTER TABLE a \(tree)")
    #expect(read("ALTER TABLE a \(actions)\nALTER TABLE b DROP COLUMN c", dialect) == "ALTER TABLE a \(tree); ALTER TABLE b DROP COLUMN c")
  }

  @Test("AC 2.1: ALTER TABLE names its table in the ways of each dialect")
  func alteredTables() {
    #expect(read("ALTER TABLE ONLY a.b DROP COLUMN c", .postgresql) == "ALTER TABLE a.b DROP COLUMN c")
    #expect(read("ALTER TABLE IF EXISTS ONLY a DROP COLUMN c", .postgresql) == "ALTER TABLE IF EXISTS a DROP COLUMN c")
    #expect(read("ALTER TABLE only DROP COLUMN c", .postgresql) == "ALTER TABLE only DROP COLUMN c")
    #expect(read("ALTER TABLE a * DROP COLUMN c", .postgresql) == "ALTER TABLE a DROP COLUMN c")
    #expect(read("ALTER FOREIGN TABLE a DROP COLUMN c", .postgresql) == "ALTER TABLE a DROP COLUMN c")
    #expect(read("ALTER TABLE a") == "ALTER TABLE a ")
    #expect(read("ALTER TABLE a\nTRUNCATE PARTITION b", .mysql) == "ALTER TABLE a TRUNCATE PARTITION b")
    #expect(read("ALTER TABLE a ALTER COLUMN b RESTART; SELECT 1", .postgresql) == "ALTER TABLE a ALTER COLUMN b RESTART; SELECT 1")
  }

  @Test("AC 2.1: a new name for a column is in the tree as such", arguments: ["RENAME COLUMN b TO c", "RENAME b TO c"])
  func renamedColumns(action: String) throws {
    guard case .alterTable(let node) = try #require(SqlParser().parse("ALTER TABLE a \(action)").statements.first) else { Issue.record("no table"); return }
    #expect(node.actions == [.renameColumn(from: "b", to: "c")])
  }

  @Test("AC 3.1: one mistake in a definition gives one error", arguments: [
    ("ALTER TABLE a AD COLUMN b INT", "ALTER TABLE a ; ERROR(AD COLUMN b INT)", "1:15 Unexpected 'AD'"), ("ALTER TABLE a ADD b INT c INT", "ALTER TABLE a ADD COLUMN b INT; ERROR(c INT)", "1:25 Unexpected 'c'"),
    ("ALTER TABLE a ADD b INT,", "ALTER TABLE a ADD COLUMN b INT", "1:25 Expected a column name"), ("ALTER TABLE a RENAME COLUMN b c", "ALTER TABLE a RENAME COLUMN b TO c", "1:31 Expected 'TO' before 'c'"),
    ("ALTER TABLE a DROP COLUMN", "ALTER TABLE a ", "1:26 Expected a column name"), ("DROP TABLE a b", "DROP TABLE a; ERROR(b)", "1:14 Unexpected 'b'"), ("DROP TABLE a,", "DROP TABLE a", "1:14 Expected a table name"),
    ("DROP TABEL a", "ERROR(DROP TABEL a)", "1:6 Unexpected 'TABEL'"), ("DROP INDEX i ON", "DROP INDEX i", "1:16 Expected a table name"), ("CREATE VIEW a AS", "ERROR(CREATE VIEW a AS)", "1:17 Expected a query"),
    ("CREATE VIEW a SELECT 1", "CREATE VIEW a AS SELECT 1", "1:15 Expected 'AS' before 'SELECT'"), ("CREATE INDEX i ON a", "CREATE INDEX i ON a ()", "1:20 Expected '('"),
    ("CREATE INDEX i ON a (b, )", "CREATE INDEX i ON a (b)", "1:25 Expected a column name before ')'"), ("CREATE INDEX i a (b)", "CREATE INDEX i ON a (b)", "1:16 Expected 'ON' before 'a'"),
    ("CREATE INDEX i ON a (b) WERE c > 1", "CREATE INDEX i ON a (b); ERROR(> 1)", "1:32 Unexpected '>'"), ("CREATE UNIQUE TABLE a (b INT)", "ERROR(CREATE UNIQUE TABLE a ( b INT ))", "1:15 Unexpected 'TABLE'"),
    ("ALTER TABLE a WITH x ADD b INT", "ALTER TABLE a ; ERROR(WITH x ADD b INT)", "1:15 Unexpected 'WITH'"),
    ("ALTER TABLE a ADD b INT, ENGINE = x, c INT", "ALTER TABLE a ADD COLUMN b INT, ENGINE = x; ERROR(c INT)", "1:38 Unexpected 'c'"),
    ("ALTER TABLE a ADD CONSTRAINT b FORIGN KEY (c) REFERENCES d, ADD e INT", "ALTER TABLE a ADD COLUMN e INT", "1:32 Expected a constraint before 'FORIGN'"),
    ("ALTER TABLE a DROP CONSTRAINT IF EXISTS", "ALTER TABLE a ", "1:40 Expected a name"),
    ("ALTER TABLE a RENAME x b TO c", "ALTER TABLE a RENAME TO x; ERROR(b TO c)", "1:24 Unexpected 'b'"),
    ("ALTER TABLE a MODIFY IF NOT b INT", "ALTER TABLE a MODIFY COLUMN b INT", "1:29 Expected 'EXISTS' before 'b'"),
    ("CREATE UNIQUE VIEW v AS SELECT 1", "ERROR(CREATE UNIQUE VIEW v AS SELECT 1)", "1:15 Unexpected 'VIEW'"), ("CREATE a = b", "ERROR(CREATE a = b)", "1:8 Unexpected 'a'"),
    ("CREATE DEFINER a VIEW b AS SELECT 1", "CREATE VIEW b AS SELECT 1", "1:16 Expected '=' before 'a'"),
    ("CREATE VIEW v AS SELECT a 1", "CREATE VIEW v AS SELECT a; ERROR(1)", "1:27 Unexpected '1'"),
    ("CREATE VIEW v VALUES (1)", "CREATE VIEW v AS VALUES (1)", "1:15 Expected 'AS' before 'VALUES'"),
    ("CREATE SCHEMA authorization", "ERROR(CREATE SCHEMA authorization)", "1:28 Expected a name"), ("CREATE SCHEMA a; b", "CREATE SCHEMA a; ERROR(b)", "1:18 Unexpected 'b'"),
    ("CREATE INDEX i ON a (b) WERE c < 1", "CREATE INDEX i ON a (b); ERROR(< 1)", "1:32 Unexpected '<'"),
    ("CREATE INDEX i ON a (b) WERE c <= 1", "CREATE INDEX i ON a (b); ERROR(<= 1)", "1:32 Unexpected '<='"),
    ("CREATE INDEX i ON a (b) WERE c >= 1", "CREATE INDEX i ON a (b); ERROR(>= 1)", "1:32 Unexpected '>='"),
    ("CREATE INDEX i ON a (b) WERE c <> 1", "CREATE INDEX i ON a (b); ERROR(<> 1)", "1:32 Unexpected '<>'"), ("DROP TABLE a ON b", "DROP TABLE a; ERROR(ON b)", "1:14 Unexpected 'ON'"),
    ("DROP VIEW a EXISTS", "DROP VIEW a; ERROR(EXISTS)", "1:13 Unexpected 'EXISTS'"),
    ("CREATE TABLE t (a INT REFERENCES b (c) ON CASCADE, d INT)", "CREATE TABLE t (a INT REFERENCES b (c) ON DELETE CASCADE, d INT)", "1:43 Expected 'DELETE' before 'CASCADE'"),
    ("CREATE TABLE t (FOREIGN KEY (a) REFERENCES b (c) ON SET NULL)", "CREATE TABLE t (FOREIGN KEY (a) REFERENCES b (c) ON DELETE SET NULL)", "1:53 Expected 'DELETE' before 'SET'"),
    ("CREATE TABLE t (a INT REFERENCES b (c) ON)", "CREATE TABLE t (a INT REFERENCES b (c))", "1:42 Expected 'DELETE' before ')'"),
    ("CREATE INDEX i; ON a (b)", "ERROR(CREATE INDEX i); ERROR(ON a ( b ))", "1:15 Expected 'ON' before ';'; 1:17 Unexpected 'ON'"),
  ])
  func mistakesInDefinitions(source: String, tree: String, message: String) {
    #expect(read(source) == tree + " !! " + message)
  }

  @Test("AC 3.1: a mistake in a definition of one dialect", arguments: [
    (SqlDialect.sqlite, "CREATE TABLE t (b INT FOREIGN KEY (c) REFERENCES u (d))", "CREATE TABLE t (b INT, FOREIGN KEY (c) REFERENCES u (d)) !! 1:23 Expected ',' before 'FOREIGN'"),
    (.sqlite, "CREATE TABLE t (b foreign, c INT)", "CREATE TABLE t (b , c INT) !! 1:26 Expected 'KEY' before ','"),
    (.sqlite, "CREATE TABLE t (b INT u (c), d FOO (-1, +2), e INT ())", "CREATE TABLE t (b INT U, d FOO(-1,+2), e INT) !! 1:25 Unexpected '('; 1:52 Unexpected '('"),
    (.postgresql, "ALTER TABLE t RENAME b", "ALTER TABLE t RENAME TO b !! 1:22 Expected 'TO' before 'b'"),
    (.sqlServer, "CREATE TABLE a (b INT IDENTITY(1, 1; SELECT 1", "CREATE TABLE a (b INT AUTO_INCREMENT); SELECT 1 !! 1:36 Expected ')' before ';'"),
    (.oracle, "CREATE TABLE a (b INT) STORAGE (INITIAL 1; SELECT 1", "CREATE TABLE a (b INT); SELECT 1 !! 1:42 Expected ')' before ';'"),
    (.sqlServer, "ALTER TABLE a REBUILD WITH (ONLINE = ON\nSELECT f(1); SELECT 2", "ALTER TABLE a REBUILD WITH (ONLINE = ON; SELECT F(1); SELECT 2 !! 2:1 Expected ')' before 'SELECT'"),
    (.sqlServer, "DROP INDEX a ON b WITH (ONLINE = ON; SELECT 1", "DROP INDEX a ON b; SELECT 1 !! 1:36 Expected ')' before ';'"),
    (.postgresql, "CREATE INDEX a ON b (c) WITH (d = f(1), e = g(2); SELECT 1", "CREATE INDEX a ON b (c); SELECT 1 !! 1:49 Expected ')' before ';'"),
    (.mysql, "CREATE TABLE t IF NOT EXISTS (a INT) (SELECT 1)", "CREATE TABLE IF NOT EXISTS t (a INT) AS (SELECT 1) !! 1:16 Unexpected 'IF'"),
    (.sqlServer, "CREATE DATABASE a IF NOT EXISTS (SELECT 1) SELECT 2", "CREATE SCHEMA a; RAW(IF NOT EXISTS ( SELECT 1 )); SELECT 2"),
  ])
  func mistakesOfOneDialect(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }
}
