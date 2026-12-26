# Acceptance Criteria — XmlParser (Swift)

**Architecture:** Lexer → Parser pipeline, dual representation (XmlValue + XmlASTNode), full SourcePosition/SourceRange tracking, diagnostics with severity
**Primary consumer:** IDE/Tooling (precise positions, error recovery, diagnostics)
**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Spec:** XML 1.0 Fifth Edition + Namespaces in XML 1.0

---

## 1. Lexer

| ID | Use Case |
|----|----------|
| L-01 | An open tag `<root>` produces a `.leftAngleBracket` token, a `.name` token with literal `root`, and a `.rightAngleBracket` token, each with correct source positions |
| L-02 | A close tag `</root>` produces a `.leftAngleBracketSlash` token, a `.name` token with literal `root`, and a `.rightAngleBracket` token |
| L-03 | A self-closing tag `<br/>` produces a `.leftAngleBracket`, `.name` (literal `br`), and `.slashRightAngleBracket` token |
| L-04 | An attribute `key="value"` inside a tag produces a `.name` token (literal `key`), an `.equals` token, and a `.attributeValue` token with `stringValue` equal to `value` and literal including the quotes |
| L-05 | An attribute with single quotes `key='value'` produces a `.name` token, an `.equals` token, and a `.attributeValue` token with `stringValue` equal to `value` |
| L-06 | Text content `Hello World` between tags produces a `.text` token with the correct literal and `stringValue` |
| L-07 | A CDATA section `<![CDATA[content]]>` produces a `.cdataSection` token with `stringValue` equal to `content` and literal including the full delimiters |
| L-08 | A comment `<!-- comment text -->` produces a `.comment` token with `stringValue` equal to ` comment text ` and literal including the delimiters |
| L-09 | A processing instruction `<?target data?>` produces a `.processingInstruction` token with the target and data accessible |
| L-10 | The XML declaration `<?xml version="1.0"?>` produces a `.xmlDeclOpen` token (`<?xml`), attribute tokens for the pseudo-attributes, and a `.piClose` token (`?>`) |
| L-11 | A namespace-prefixed element name `ns:local` produces a `.name` token whose literal is `ns:local` with the colon preserved |
| L-12 | An `xmlns` attribute `xmlns:prefix="uri"` produces the appropriate `.name` (`xmlns:prefix`), `.equals`, and `.attributeValue` tokens |
| L-13 | A default namespace attribute `xmlns="uri"` produces `.name` (`xmlns`), `.equals`, and `.attributeValue` tokens |
| L-14 | A built-in entity reference `&amp;` inside text produces a `.entityReference` token with `stringValue` equal to `&` and literal `&amp;` |
| L-15 | Each of the five built-in entity references (`&amp;`, `&lt;`, `&gt;`, `&apos;`, `&quot;`) produces the correct decoded `stringValue` (`&`, `<`, `>`, `'`, `"`) |
| L-16 | A decimal character reference `&#65;` produces a `.charReference` token with `stringValue` equal to `A` |
| L-17 | A hexadecimal character reference `&#x41;` produces a `.charReference` token with `stringValue` equal to `A` |
| L-18 | A user-defined entity reference `&myEntity;` produces a `.entityReference` token with literal `&myEntity;` and the entity name `myEntity` accessible |
| L-19 | A parameter entity reference `%myParam;` inside DTD context produces a `.parameterEntityReference` token with the name `myParam` |
| L-20 | The `<!DOCTYPE` keyword produces a `.doctypeOpen` token |
| L-21 | The `<!ELEMENT` keyword produces a `.elementDecl` token |
| L-22 | The `<!ATTLIST` keyword produces a `.attlistDecl` token |
| L-23 | The `<!ENTITY` keyword produces a `.entityDecl` token |
| L-24 | The `<!NOTATION` keyword produces a `.notationDecl` token |
| L-25 | The keyword `SYSTEM` inside a DOCTYPE or entity declaration produces a `.systemKeyword` token |
| L-26 | The keyword `PUBLIC` inside a DOCTYPE produces a `.publicKeyword` token |
| L-27 | DTD internal subset delimiters `[` and `]` produce `.leftBracket` and `.rightBracket` tokens respectively |
| L-28 | Whitespace between tag components (e.g., between attributes) produces `.whitespace` tokens, and position tracking advances correctly. Concatenating all token literals (including whitespace tokens) reproduces the original source exactly |
| L-29 | Multiline input correctly tracks line and column numbers across newline boundaries for all token types |
| L-30 | Byte offsets are tracked correctly for each token in a sequence, and extracting the substring at the token range from the source produces the token's literal |
| L-31 | An EOF token is appended at the end of the token stream with no diagnostics for valid input |
| L-32 | A general entity reference `&name;` inside an attribute value produces a `.entityReference` token with the correct name |
| L-33 | A character reference `&#x20AC;` (Euro sign) produces a `.charReference` token with `stringValue` equal to the Euro sign character |
| L-34 | DTD content model tokens `EMPTY`, `ANY`, `#PCDATA`, `#REQUIRED`, `#IMPLIED`, `#FIXED` are each recognized as their own token kind |
| L-35 | Parentheses `(` and `)` within DTD content models produce `.leftParen` and `.rightParen` tokens |
| L-36 | DTD content model operators `|`, `,`, `?`, `*`, `+` each produce their correct token kind within DTD context |
| L-37 | The keyword `NDATA` in an entity declaration produces a `.ndataKeyword` token |

---

## 2. Lexer Edge Cases

| ID | Use Case |
|----|----------|
| LE-01 | Empty input produces only an EOF token with no diagnostics |
| LE-02 | Whitespace-only input (spaces, tabs, newlines, carriage returns) produces only whitespace text and an EOF token, with no error diagnostics |
| LE-03 | CRLF (`\r\n`) line endings correctly increment the line counter by one (not two) and a lone `\r` also increments the line counter |
| LE-04 | A CDATA section containing the subsequence `]]` (without `>`) does not prematurely terminate the section |
| LE-05 | A CDATA section containing `<`, `>`, and `&` characters preserves them literally in `stringValue` without treating them as markup or references |
| LE-06 | A comment containing `--` inside its body (e.g., `<!-- a -- b -->`) is still scanned as a single comment token (per XML 1.0: `--` is not allowed inside comments, but the lexer should still produce the token and flag a diagnostic) |
| LE-07 | A processing instruction with no data portion `<?target?>` produces a valid token with empty data |
| LE-08 | A processing instruction with whitespace-only data `<?target   ?>` produces a token with whitespace-only data |
| LE-09 | An element name starting with an underscore `<_root>` is recognized as a valid name token |
| LE-10 | An element name containing Unicode letters (e.g., `<données>` with accented e, `<datos>`, CJK characters) is recognized as a valid name token |
| LE-11 | An element name containing digits after the first character `<h1>` is recognized as a valid name token |
| LE-12 | An element name containing hyphens and dots `<my-element.v2>` is recognized as a valid name token |
| LE-13 | Very long text content (10,000+ characters) produces a single `.text` token without error |
| LE-14 | Very long attribute values (10,000+ characters) are accepted without error |
| LE-15 | Consecutive text segments separated by entity references (e.g., `hello&amp;world`) produce separate text and entity reference tokens in the correct order |
| LE-16 | An attribute value containing both single and double quotes uses the opposite quote character as the delimiter and is scanned correctly |
| LE-17 | A self-closing tag with whitespace before the slash `<br />` produces the correct tokens |
| LE-18 | Multiple adjacent comments `<!-- a --><!-- b -->` produce two separate `.comment` tokens |
| LE-19 | Whitespace between the `<` and tag name (which is invalid XML) is handled gracefully by the lexer |
| LE-20 | A BOM (byte order mark U+FEFF) at the start of input is skipped without producing a token or diagnostic |

---

## 3. Lexer Error Handling

| ID | Use Case |
|----|----------|
| LR-01 | An unterminated comment `<!-- no end` produces a `.comment` token with the partial content and an error diagnostic mentioning "Unterminated" |
| LR-02 | An unterminated CDATA section `<![CDATA[no end` produces a `.cdataSection` token with partial content and an error diagnostic mentioning "Unterminated" |
| LR-03 | An unterminated attribute string `key="no end` produces an `.attributeValue` token with partial content and an error diagnostic mentioning "Unterminated" |
| LR-04 | An unterminated processing instruction `<?target no end` produces a token with partial content and an error diagnostic mentioning "Unterminated" |
| LR-05 | An element name starting with a digit `<1element>` produces an error diagnostic mentioning "Invalid name" |
| LR-06 | An element name starting with a period `<.element>` produces an error diagnostic mentioning "Invalid name" |
| LR-07 | An element name starting with a hyphen `<-element>` produces an error diagnostic mentioning "Invalid name" |
| LR-08 | A malformed entity reference with no semicolon `&amp` produces a partial token and an error diagnostic mentioning "Expected ';'" |
| LR-09 | A malformed character reference with non-digit characters `&#xyz;` produces an error diagnostic mentioning "Invalid character reference" |
| LR-10 | A malformed hex character reference with non-hex characters `&#xZZZZ;` produces an error diagnostic mentioning "Invalid character reference" |
| LR-11 | A character reference to an invalid XML character `&#0;` (null) produces an error diagnostic mentioning "Invalid XML character" |
| LR-12 | A character reference to an invalid code point `&#xD800;` (surrogate) produces an error diagnostic mentioning "Invalid" |
| LR-13 | An unexpected character outside of any tag context (e.g., a bare `]` or control character) produces an `.unknown` token and an error diagnostic |
| LR-14 | A malformed tag opening `<!` that does not match DOCTYPE, CDATA, comment, ELEMENT, ATTLIST, ENTITY, or NOTATION produces an error diagnostic mentioning "Invalid markup" |
| LR-15 | Input containing multiple distinct errors collects all error diagnostics (at least 3) in a single pass |
| LR-16 | An unterminated open tag `<element attr="value"` without the closing `>` produces an error diagnostic mentioning "Expected '>'" |
| LR-17 | An entity reference with an empty name `&;` produces an error diagnostic mentioning "Empty" or "Invalid" entity reference |
| LR-18 | A double hyphen `--` inside a comment body produces a warning diagnostic mentioning "not allowed in comments" per XML 1.0 spec |
| LR-19 | A comment ending with three hyphens `--->` produces an error diagnostic (the `--` must be immediately followed by `>`) |
| LR-20 | An unexpected EOF in the middle of a tag `<element` produces an error diagnostic mentioning "Unexpected end of input" |

---

## 4. Parser: Elements and Content

| ID | Use Case |
|----|----------|
| P-01 | A document with a single empty element `<root/>` parses to an `XmlValue.element` with name `root`, no attributes, and no children, with an AST range spanning the entire tag |
| P-02 | A document with open/close tags `<root></root>` parses to an `XmlValue.element` with name `root` and empty children |
| P-03 | A single attribute `<root key="value"/>` parses with the attribute name `key` and value `value` accessible on the element |
| P-04 | Multiple attributes `<root a="1" b="2" c="3"/>` parses all three attributes in order on the element |
| P-05 | Text content `<root>Hello World</root>` parses to an element containing one `.text` child with value `Hello World` |
| P-06 | Nested elements `<a><b><c/></b></a>` parse to the correct three-level tree structure |
| P-07 | Mixed content `<p>Hello <b>World</b>!</p>` parses to an element with a text child, an element child, and another text child, in order |
| P-08 | Multiple child elements `<root><a/><b/><c/></root>` parse all three children in document order |
| P-09 | An element with both attributes and children `<div class="main"><p>text</p></div>` parses both the attribute and the child correctly |
| P-10 | Whitespace-only text content `<root>   </root>` parses to an element containing a `.text` child whose value is whitespace |
| P-11 | Significant whitespace between elements in mixed content is preserved as text nodes |
| P-12 | An attribute value containing entity references `<a href="a&amp;b"/>` resolves to `a&b` in the parsed attribute value |
| P-13 | An element containing only a CDATA section `<root><![CDATA[data]]></root>` parses with a `.cdata` child whose value is `data` |
| P-14 | An element containing only a comment `<root><!-- comment --></root>` parses with a `.comment` child |
| P-15 | An element containing only a processing instruction `<root><?pi data?></root>` parses with a `.processingInstruction` child |
| P-16 | The AST node for `<root/>` has a half-open range `[0, 7)` — start offset 0 (inclusive) and end offset 7 (exclusive), matching Swift `Range<String.Index>` convention |
| P-17 | The AST for `<root key="value"/>` contains an attribute AST node with correct key offset, equals offset, and value range |
| P-18 | Deeply nested elements (50 levels deep) parse successfully without errors |
| P-19 | An element with an attribute whose value contains `<` via character reference `&#60;` resolves the value correctly to `<` |
| P-20 | Empty element tags `<root></root>` and self-closing tags `<root/>` both produce elements with zero children and are structurally equivalent in XmlValue |

---

## 5. Parser: XML Declaration

| ID | Use Case |
|----|----------|
| XD-01 | A minimal XML declaration `<?xml version="1.0"?>` parses with version `1.0`, no encoding, and no standalone attribute |
| XD-02 | An XML declaration with encoding `<?xml version="1.0" encoding="UTF-8"?>` parses with encoding `UTF-8` |
| XD-03 | An XML declaration with standalone `<?xml version="1.0" standalone="yes"?>` parses with standalone value `"yes"` |
| XD-04 | A full XML declaration `<?xml version="1.0" encoding="UTF-8" standalone="no"?>` parses with version `1.0`, encoding `UTF-8`, and standalone value `"no"` |
| XD-05 | The XML declaration is represented as a distinct node in the AST with its own source range |
| XD-06 | The version attribute with single quotes `<?xml version='1.0'?>` parses correctly |
| XD-07 | An XML declaration missing the version attribute produces an error diagnostic mentioning "version" as required |
| XD-08 | An XML declaration with attributes in wrong order `<?xml encoding="UTF-8" version="1.0"?>` produces an error diagnostic about attribute order |
| XD-09 | An XML declaration that does not appear at the very start of the document (preceded by whitespace or content) produces an error diagnostic |
| XD-10 | An XML declaration with an unsupported version `<?xml version="2.0"?>` produces an `.error` diagnostic (the version does not match the `VersionNum` production `'1.' [0-9]+`) |
| XD-11 | An XML declaration with an invalid standalone value `<?xml version="1.0" standalone="maybe"?>` produces an error diagnostic |
| XD-12 | A document without an XML declaration parses successfully with defaults (version 1.0 implied) |
| XD-13 | `<?xml version='1.0' standalone=''?>` produces an `.error` diagnostic mentioning 'invalid standalone value'. Only `"yes"` and `"no"` are permitted |

---

## 6. Parser: Namespaces

| ID | Use Case |
|----|----------|
| NS-01 | A default namespace declaration `<root xmlns="http://example.com">` parses with the namespace URI `http://example.com` associated with the element |
| NS-02 | A prefixed namespace declaration `<root xmlns:ns="http://example.com">` registers prefix `ns` with URI `http://example.com` |
| NS-03 | A prefixed element `<ns:child/>` within a namespace scope resolves to the correct namespace URI |
| NS-04 | A prefixed attribute `<root ns:attr="val"/>` within a namespace scope resolves the attribute to the correct namespace URI |
| NS-05 | Namespace declarations on a parent apply to all descendants until overridden |
| NS-06 | A child element can override the default namespace `<root xmlns="uri1"><child xmlns="uri2"/></root>` with `child` resolving to `uri2` |
| NS-07 | A child element can rebind a prefix `<root xmlns:ns="uri1"><child xmlns:ns="uri2"><ns:elem/></child></root>` with `ns:elem` resolving to `uri2` |
| NS-08 | After a namespace scope ends, the previous binding is restored (lexical scoping): in `<root xmlns:ns="uri1"><child xmlns:ns="uri2"/><ns:elem/></root>`, the final `ns:elem` resolves to `uri1`. This also holds when `child` has content |
| NS-09 | An element with no namespace prefix and no default namespace declaration has no namespace URI (null namespace) |
| NS-10 | An undeclared prefix `<ns:root/>` without any `xmlns:ns` in scope produces an error diagnostic mentioning "Undeclared namespace prefix" |
| NS-11 | The `xmlns` prefix itself is never in scope as a regular prefix — using `xmlns:xmlns="..."` is an error |
| NS-12 | The prefix `xml` is implicitly bound to `http://www.w3.org/XML/1998/namespace` without requiring a declaration |
| NS-13 | Attributes with the same local name but different namespace prefixes are distinct and do not conflict |
| NS-14 | Attributes with the same local name and the same namespace URI (via different prefixes) produce a duplicate attribute error diagnostic |
| NS-15 | Multiple namespace declarations on a single element `<root xmlns:a="uri1" xmlns:b="uri2">` are all registered correctly |
| NS-16 | An empty namespace URI `xmlns=""` undeclares the default namespace, so unprefixed descendants are in no namespace |
| NS-17 | An empty namespace URI for a prefixed namespace `xmlns:ns=""` produces an error diagnostic (forbidden in Namespaces 1.0) |
| NS-18 | The `XmlValue` representation includes the resolved namespace URI and local name for elements and attributes |
| NS-19 | The AST representation preserves the original prefix, local name, and namespace URI for elements and attributes |
| NS-20 | `xml:` prefix rebinding prohibition — `xmlns:xml="http://wrong.example.com/"` produces an `.error` diagnostic: "The 'xml' prefix must not be bound to any namespace other than 'http://www.w3.org/XML/1998/namespace'." |
| NS-21 | `xmlns` URI binding prohibition — `xmlns:foo="http://www.w3.org/2000/xmlns/"` produces an `.error` diagnostic: "No prefix may be bound to the namespace 'http://www.w3.org/2000/xmlns/'." |
| NS-22 | Unprefixed attribute not in default namespace — `<root xmlns="http://example.com" attr="val"/>` has attribute `attr` with `namespaceURI: nil`. The default namespace applies to elements, not to unprefixed attributes |

---

## 7. Parser: CDATA, Comments, and Processing Instructions

| ID | Use Case |
|----|----------|
| CC-01 | A CDATA section `<![CDATA[raw <content> & stuff]]>` parses to an `XmlValue.cdata` with value `raw <content> & stuff` (no entity/markup interpretation) |
| CC-02 | An empty CDATA section `<![CDATA[]]>` parses to a `.cdata` child with an empty string value |
| CC-03 | A CDATA section containing the string `]]` (without `>` immediately after) preserves the content literally |
| CC-04 | Adjacent CDATA sections `<![CDATA[a]]><![CDATA[b]]>` produce two separate `.cdata` child nodes |
| CC-05 | The AST node for a CDATA section has a range spanning from `<![CDATA[` to `]]>` inclusive |
| CC-06 | A comment `<!-- text -->` parses to an `XmlValue.comment` with value ` text ` |
| CC-07 | An empty comment `<!---->` parses to a `.comment` child with an empty string value |
| CC-08 | A comment at the document level (before or after the root element) is represented in the AST |
| CC-09 | Multiple comments at the document level are all preserved in the AST in document order |
| CC-10 | The AST node for a comment has a range spanning from `<!--` to `-->` inclusive |
| CC-11 | A processing instruction `<?mypi some data here?>` parses to an `XmlValue.processingInstruction` with target `mypi` and data `some data here` |
| CC-12 | A processing instruction with no data `<?mypi?>` parses with target `mypi` and empty or nil data |
| CC-13 | A processing instruction at the document level (before or after root element) is represented in the AST |
| CC-14 | The PI target name `xml` (case-insensitive variations `XML`, `Xml`, etc.) is reserved for XML declarations and produces an error diagnostic if used as a regular PI |
| CC-15 | The AST node for a processing instruction has a range spanning from `<?` to `?>` inclusive |
| CC-16 | CDATA sections, comments, and processing instructions appearing as siblings of text and elements within mixed content are all preserved in correct document order |

---

## 8. Parser: DTD

| ID | Use Case |
|----|----------|
| DTD-01 | A minimal DOCTYPE `<!DOCTYPE root>` parses with the root element name `root` |
| DTD-02 | A DOCTYPE with a SYSTEM identifier `<!DOCTYPE root SYSTEM "root.dtd">` parses with the system URI `root.dtd` |
| DTD-03 | A DOCTYPE with a PUBLIC identifier `<!DOCTYPE root PUBLIC "-//Example//DTD//EN" "root.dtd">` parses with both the public ID and system URI |
| DTD-04 | A DOCTYPE with an internal subset `<!DOCTYPE root [ <!ELEMENT root (#PCDATA)> ]>` parses the internal subset declarations |
| DTD-05 | A DOCTYPE with both an external reference and internal subset `<!DOCTYPE root SYSTEM "root.dtd" [ <!ENTITY extra "value"> ]>` parses both |
| DTD-06 | An ELEMENT declaration with content `EMPTY` `<!ELEMENT br EMPTY>` parses with content model `empty` |
| DTD-07 | An ELEMENT declaration with content `ANY` `<!ELEMENT container ANY>` parses with content model `any` |
| DTD-08 | An ELEMENT declaration with `#PCDATA` `<!ELEMENT title (#PCDATA)>` parses with content model `pcdata` |
| DTD-09 | An ELEMENT declaration with a sequence content model `<!ELEMENT person (name, age)>` parses the sequence of child elements |
| DTD-10 | An ELEMENT declaration with a choice content model `<!ELEMENT choice (a \| b \| c)>` parses the choices |
| DTD-11 | An ELEMENT declaration with occurrence indicators `<!ELEMENT items (item+)>` parses `+`, `*`, and `?` modifiers |
| DTD-12 | A mixed content model `<!ELEMENT para (#PCDATA \| em \| strong)*>` parses correctly |
| DTD-13 | An ATTLIST declaration `<!ATTLIST img src CDATA #REQUIRED>` parses the element name, attribute name, type, and default. References in a default value stay as written |
| DTD-14 | An ATTLIST with multiple attributes `<!ATTLIST input type CDATA #IMPLIED value CDATA #IMPLIED>` parses all attribute definitions |
| DTD-15 | An ATTLIST with type `ID` `<!ATTLIST elem id ID #REQUIRED>` parses the ID type |
| DTD-16 | An ATTLIST with type `IDREF` or `IDREFS` parses correctly |
| DTD-17 | An ATTLIST with enumerated type `<!ATTLIST color value (red \| green \| blue) "red">` parses the enumeration values and default |
| DTD-18 | An ATTLIST default `#FIXED "value"` parses both the fixed keyword and the fixed value |
| DTD-19 | A general ENTITY declaration `<!ENTITY copyright "Copyright 2024">` parses the entity name and replacement text. The replacement text has its character references resolved and all other references as written. The first declaration of a name counts |
| DTD-20 | A general ENTITY with external reference `<!ENTITY logo SYSTEM "logo.xml">` parses the system URI |
| DTD-21 | A parameter ENTITY declaration `<!ENTITY % common "id ID #REQUIRED">` parses with the `%` marker and the entity name |
| DTD-22 | A NOTATION declaration `<!NOTATION gif SYSTEM "image/gif">` parses the notation name and system identifier |
| DTD-23 | A NOTATION declaration with PUBLIC identifier `<!NOTATION html PUBLIC "-//W3C//DTD HTML//EN">` parses correctly |
| DTD-24 | An unparsed entity declaration `<!ENTITY logo SYSTEM "logo.gif" NDATA gif>` parses the NDATA notation reference |
| DTD-25 | The DTD is represented as a distinct section in the AST with its own range, containing child nodes for each declaration |
| DTD-26 | The AST preserves the order of declarations within the internal subset |
| DTD-27 | An ATTLIST with type `NMTOKEN` or `NMTOKENS` parses correctly |
| DTD-28 | An ATTLIST with type `ENTITY` or `ENTITIES` parses correctly |
| DTD-29 | An ATTLIST with type `NOTATION` and an enumeration `<!ATTLIST image format NOTATION (gif \| jpeg) #REQUIRED>` parses correctly |
| DTD-30 | A DOCTYPE referencing only a PUBLIC identifier without a SYSTEM URI `<!DOCTYPE root PUBLIC "-//Example//DTD//EN">` produces an `.error` diagnostic: "PUBLIC external ID requires a system literal." Per XML 1.0 Fifth Edition section 2.8, the `ExternalID` production requires a SystemLiteral after the PubidLiteral; a PUBLIC identifier without a SYSTEM URI is only valid in NOTATION declarations |

---

## 9. Parser: Entity Resolution

| ID | Use Case |
|----|----------|
| ER-01 | The built-in entity `&amp;` resolves to `&` in text content |
| ER-02 | The built-in entity `&lt;` resolves to `<` in text content |
| ER-03 | The built-in entity `&gt;` resolves to `>` in text content |
| ER-04 | The built-in entity `&apos;` resolves to `'` in text content |
| ER-05 | The built-in entity `&quot;` resolves to `"` in text content |
| ER-06 | Built-in entities in attribute values `<a href="a&amp;b">` resolve correctly to `a&b` |
| ER-07 | A decimal character reference `&#169;` resolves to the copyright symbol in text content |
| ER-08 | A hex character reference `&#xA9;` resolves to the copyright symbol in text content |
| ER-09 | A hex character reference with uppercase `&#xA9;` and lowercase `&#xa9;` both resolve to the same character |
| ER-10 | A character reference to a multi-byte Unicode code point `&#x1F600;` (grinning face) resolves to the correct emoji character |
| ER-11 | Character references in attribute values `<elem attr="&#60;value&#62;"/>` resolve to `<value>` |
| ER-12 | Multiple entity references in a single text node `&lt;div class=&quot;x&quot;&gt;` resolve to `<div class="x">` |
| ER-13 | A user-defined general entity reference `&myEntity;` declared in the DTD internal subset `<!ENTITY myEntity "replacement">` resolves to `replacement` in text content. The same holds in attribute values, also in a namespace name such as `xmlns:owl="&owl;"`, and inside the text of other entities |
| ER-14 | A user-defined entity whose replacement text contains built-in entity references is resolved recursively. Each reference is resolved exactly once, so `&amp;lt;` inside an entity gives `&lt;` |
| ER-15 | An undeclared entity reference `&unknown;` produces an error diagnostic mentioning "Undeclared entity" and is preserved literally or replaced with a placeholder. The same holds in attribute values |
| ER-16 | A parameter entity reference `%params;` in the DTD internal subset is recognized but NOT expanded; it is stored as-is and a `.warning` diagnostic is emitted mentioning "Parameter entity expansion not supported" |
| ER-17 | Character references `&#9;` (tab), `&#10;` (LF), `&#13;` (CR) resolve to the correct whitespace characters |
| ER-18 | A character reference to an invalid XML character `&#1;` produces an error diagnostic. The full set of invalid XML characters includes: U+0000 (null), U+0001-U+0008, U+000B, U+000C, U+000E-U+001F (control characters), U+D800-U+DFFF (surrogates), U+FFFE, U+FFFF. Only U+0009, U+000A, and U+000D are valid among the C0 control range |
| ER-19 | The XmlValue text representation contains the fully resolved text (entity references replaced with their values) |
| ER-20 | The AST preserves entity reference nodes as distinct children so IDE tooling can map back to the original source |
| ER-21 | External entity warning — `&external;` where `external` is declared with a SYSTEM identifier produces a `.warning` diagnostic: "External entity not supported: 'external'." The entity reference is preserved unexpanded |
| ER-22 | A self-referential entity definition `<!ENTITY loop '&loop;'>` produces an `.error` diagnostic mentioning 'recursive entity reference' (XML 1.0 section 4.1 WFC "No Recursion"). Mutual recursion (`<!ENTITY a '&b;'> <!ENTITY b '&a;'>`) also produces an `.error` diagnostic. To prevent entity bombs, the text that entities add to a document is limited to 10 MB, or to ten times the size of the document if that is more (both in UTF-8 bytes), every use counted. The first reference past it produces an `entityTextLimitExceeded` error; it and all later ones are kept as they are |

---

## 10. Parser Edge Cases

| ID | Use Case |
|----|----------|
| PE-01 | Empty input produces `nil` for both value and AST, with an error diagnostic mentioning "end of input" or "Empty document" |
| PE-02 | Whitespace-only input produces `nil` value with an error diagnostic mentioning "Empty" or no root element |
| PE-03 | Deeply nested elements (200 levels) parse successfully without errors |
| PE-04 | Excessively nested elements (1000+ levels) trigger one depth-limit error diagnostic mentioning "nesting depth", also for 100,000 levels |
| PE-05 | An element with 100 attributes parses all attributes correctly |
| PE-06 | Unicode element names (e.g., Chinese, Japanese, Arabic characters in names) are parsed correctly |
| PE-07 | Unicode attribute values and text content including CJK characters, emoji, and combining characters are parsed correctly |
| PE-08 | Multiple namespace declarations from different prefixes on a single element are all tracked correctly |
| PE-09 | An empty self-closing element with no attributes `<x/>` has an AST range of exactly 4 characters |
| PE-10 | Whitespace positions in `<root   attr = "val"  >` track the correct column for each token including the extra spaces |
| PE-11 | A document with only the XML declaration and a root element `<?xml version="1.0"?><root/>` parses both components |
| PE-12 | A document with comments and PIs before the root element `<!-- comment --><?pi?><root/>` preserves all prolog content in the AST |
| PE-13 | A document with comments and PIs after the root element `<root/><!-- comment --><?pi?>` preserves all epilog content in the AST |
| PE-14 | An attribute value that is an empty string `<elem attr=""/>` parses with the attribute value as an empty string |
| PE-15 | The `XmlParseResult.tokens` array is populated with all tokens from the lexer |
| PE-16 | A large document (10,000+ nodes) parses without performance degradation or crashes. The nodes may have content, and 512 KB of stack are enough |
| PE-17 | An element name that is exactly the maximum length allowed (very long name) is accepted |
| PE-18 | A document with all five built-in entities used in both text and attribute values resolves every occurrence correctly |
| PE-19 | Text content consisting solely of whitespace characters between child elements in non-mixed content is preserved as text nodes |
| PE-20 | A self-closing tag with multiple namespace attributes `<root xmlns="a" xmlns:b="c"/>` parses all namespaces |
| PE-21 | Depth limit — 512 levels of element nesting parses successfully. 513 levels produces an `.error` diagnostic: "Maximum element nesting depth exceeded (512)." The parser uses a counter, not recursive call depth, for this check. The element at level 513 is left out with everything in it, and the parser goes on behind it: `<r>` + 600 levels + `<b/></r>` gives this one message, and `b` is a child of `r` |
| PE-22 | The literal string `]]>` appearing in text content (outside a CDATA section) produces an `.error` diagnostic. This is a well-formedness constraint per XML 1.0 section 2.4 |

---

## 11. Parser Error Recovery

| ID | Use Case |
|----|----------|
| PR-01 | Mismatched tags `<a></b>` produce an error diagnostic mentioning "Mismatched" or tag name mismatch and the parser recovers to continue |
| PR-02 | An unclosed tag `<root><child>` (EOF without closing tags) produces error diagnostics for the unclosed elements and returns a partial AST |
| PR-03 | A missing attribute value `<elem attr=>` produces an error diagnostic mentioning "Expected attribute value" and the parser recovers: the element does not have this attribute, and keeps all others, as `c` in `<elem attr= c="2"/>` |
| PR-04 | A duplicate attribute `<elem a="1" a="2">` produces an error diagnostic mentioning "Duplicate attribute" |
| PR-05 | Invalid nesting in HTML-like content `<b><i></b></i>` produces an error diagnostic about mismatched tags and recovers to produce a partial AST |
| PR-06 | A document with no root element (only comments and PIs) produces an error diagnostic mentioning "No root element" |
| PR-07 | A document with multiple root elements `<a/><b/>` produces an error diagnostic mentioning "Multiple root elements" or "Trailing content" and parses the first root |
| PR-08 | Trailing content after the root element close tag `<root/>extra text` produces an error diagnostic about unexpected trailing content |
| PR-09 | A missing `>` in a close tag `</root` (EOF) produces an error diagnostic mentioning "Expected '>'" |
| PR-10 | An attribute without quotes `<elem attr=value>` produces a `.warning` diagnostic: "Attribute value not quoted." The value is captured up to the next whitespace, `>` or `/>`; references in it are resolved. The attributes behind it are read as usual |
| PR-11 | An ampersand that is not part of a valid reference `<root>a & b</root>` produces an error diagnostic mentioning "Invalid" or "Unescaped '&'" |
| PR-12 | A `<` character in text content that is not the start of valid markup `<root>a < b</root>` produces an error diagnostic mentioning "Unescaped '<'" |
| PR-13 | Error position accuracy: an error on line 5 of multiline input reports the position on line 5 with the correct column |
| PR-14 | Multiple errors in a single document (e.g., mismatched tag, duplicate attribute, unescaped ampersand) produce at least 3 diagnostics collected in a single pass |
| PR-15 | An unclosed root tag with children `<root><a/><b/>` produces error diagnostics and still returns a partial AST containing the successfully parsed children |
| PR-16 | A close tag with attributes `</root attr="val">` produces an error diagnostic (attributes are not allowed on close tags) |
| PR-17 | An XML declaration with unknown attributes `<?xml version="1.0" foo="bar"?>` produces an error diagnostic about the unknown attribute |
| PR-18 | A DTD declaration with syntax errors still produces a partial DTD AST and collects diagnostics for the errors |
| PR-19 | A well-formed document fragment (no root element, just mixed content) produces diagnostics but still builds a partial AST for the content present |
| PR-20 | An element with a namespace prefix declared on a later sibling `<ns:a/><b xmlns:ns="uri"/>` produces an "Undeclared namespace prefix" diagnostic for the first element |
| PR-21 | Whitespace tokens in tag — `<root  attr = "val" >` produces `.whitespace` tokens between all tag components. Token concatenation reproduces the exact source including extra spaces |
| PR-22 | A `<?xml ...?>` declaration appearing inside element content (not at the document prolog) produces an `.error` diagnostic. The XML declaration is only valid before any other content per XML 1.0 section 2.8 |
| PR-23 | A `<!DOCTYPE ...>` appearing after the root element produces an `.error` diagnostic. The DOCTYPE declaration must precede the root element per XML 1.0 section 2.8 |

---

## 12. File Reader

| ID | Use Case |
|----|----------|
| FR-01 | A valid UTF-8 XML file on disk is read and its content is returned as a string for parsing |
| FR-02 | A valid UTF-8 file with a BOM (byte order mark `EF BB BF`) is read and the BOM is stripped before parsing |
| FR-03 | A UTF-16 LE file with a BOM (`FF FE`) is detected, transcoded to a string, and returned for parsing |
| FR-04 | A UTF-16 BE file with a BOM (`FE FF`) is detected, transcoded to a string, and returned for parsing |
| FR-05 | Attempting to read a non-existent file path throws a `fileNotFound` error |
| FR-06 | Attempting to read a file with invalid/corrupted encoding throws an `invalidEncoding` error |
| FR-07 | The encoding declared in the XML declaration `<?xml version="1.0" encoding="UTF-8"?>` is respected: a file without a BOM that is not valid UTF-8 is read in it, and so is a file with ASCII bytes only (ISO-2022-JP). If the file has another encoding than the declared one, or the declared one is unknown, it is read as the BOM says or as UTF-8, and an `encodingMismatch` warning stands at the declared name. A file that fits neither throws `invalidEncoding`. The text for `parse(_:)` has no encoding, so there is no such warning |
| FR-08 | An XML file with no BOM and no XML declaration defaults to UTF-8 encoding |
| FR-09 | A file containing only a BOM and no other content produces an appropriate error (empty document) |

---

## 13. Integration

| ID | Use Case |
|----|----------|
| IN-01 | Parsing fixture `simple_element.xml` (a root element with text content) returns the correct element name and text value with no errors |
| IN-02 | Parsing fixture `nested_elements.xml` returns the correct nested structure with multiple levels of children |
| IN-03 | Parsing fixture `attributes.xml` returns elements with all attributes correctly parsed including namespace attributes |
| IN-04 | Parsing fixture `mixed_content.xml` returns elements with interleaved text, child elements, CDATA, and comments in correct order |
| IN-05 | Parsing fixture `namespaces.xml` returns elements and attributes with correctly resolved namespace URIs |
| IN-06 | Parsing fixture `entities.xml` returns text content with all built-in and character references resolved |
| IN-07 | Parsing fixture `dtd_internal.xml` returns a document with the DTD internal subset parsed and entity declarations usable |
| IN-08 | Parsing fixture `cdata_comments_pi.xml` returns CDATA sections, comments, and processing instructions as separate child nodes |
| IN-09 | Parsing fixture `unicode.xml` returns correctly decoded Unicode strings including CJK characters, emoji, accented characters, and character references |
| IN-10 | Calling `parseFile(at:)` with a non-existent path throws a `fileNotFound` error |
| IN-11 | The `tokenize(_:)` API returns the correct token kinds and count for a simple element input |
| IN-12 | The `parse(_:)` API returns a complete `XmlParseResult` with value, AST, tokens, and empty diagnostics for valid input |
| IN-13 | The `parse(_:)` API returns a non-nil partial result and `hasErrors == true` for malformed input with recoverable errors |
| IN-14 | The `hasErrors` property returns `false` for valid input and `true` for input with errors |
| IN-15 | Parsing fixture `xml_declaration.xml` returns a document with the XML declaration attributes (version, encoding, standalone) accessible |
| IN-16 | Parsing fixture `full_document.xml` (declaration + DTD + root with namespaces, entities, CDATA, comments, PIs) returns a complete, correct result with no errors |

---

## 14. End-to-End

| ID | Use Case |
|----|----------|
| E2E-01 | A valid XML document round-trips through `parse(_:)` producing a non-nil value, non-nil AST, and no errors |
| E2E-02 | The AST root node range covers the entire input from offset 0 to the source string length |
| E2E-03 | The non-EOF tokens span from offset 0 to the source string length, covering the entire input with no gaps |
| E2E-04 | The `XmlValue` tree and `XmlASTNode` tree are structurally consistent (matching element names, attribute counts, child counts at every level) |
| E2E-05 | A complex multi-level document with XML declaration, DTD, namespaces, mixed content, CDATA, comments, PIs, and entity references parses with all values accessible at every nesting depth |
| E2E-06 | Malformed input with recoverable errors still produces a partial `XmlValue` element containing the successfully parsed children and attributes |
| E2E-07 | Every token produced by the lexer has a valid source range where extracting the substring from the original input produces the token's literal text |
| E2E-08 | Every AST node has a valid source range, and no child node range extends beyond its parent node range |
| E2E-09 | Diagnostics produced by both the lexer and parser are all present in `XmlParseResult.diagnostics`, in source-order by position |
| E2E-10 | Every diagnostic has a non-empty message, a valid severity (error or warning), and a source position with accurate line and column |
| E2E-11 | A document using all XML features (declaration, DOCTYPE with internal subset, namespace-prefixed elements, default namespace, attributes, text, CDATA, comments, PIs, all five built-in entities, decimal and hex character references) parses completely and correctly |
| E2E-12 | The parser produces identical results when parsing a document from a string via `parse(_:)` versus reading from a file via `parseFile(at:)` for the same UTF-8 content |

---

## 15. Summary

| # | Section | ID Prefix | Count |
|---|---------|-----------|-------|
| 1 | Lexer | L- | 37 |
| 2 | Lexer Edge Cases | LE- | 20 |
| 3 | Lexer Error Handling | LR- | 20 |
| 4 | Parser: Elements and Content | P- | 20 |
| 5 | Parser: XML Declaration | XD- | 13 |
| 6 | Parser: Namespaces | NS- | 22 |
| 7 | Parser: CDATA, Comments, PIs | CC- | 16 |
| 8 | Parser: DTD | DTD- | 30 |
| 9 | Parser: Entity Resolution | ER- | 22 |
| 10 | Parser Edge Cases | PE- | 22 |
| 11 | Parser Error Recovery | PR- | 23 |
| 12 | File Reader | FR- | 9 |
| 13 | Integration | IN- | 16 |
| 14 | End-to-End | E2E- | 12 |
| | **Total** | | **282** |

---

## 16. API Surface

| ID | Expected Behavior |
|----|-------------------|
| API-01 | `XmlParser.tokenize(_ source: String) -> [XmlToken]` converts raw XML into an ordered token array synchronously |
| API-02 | `XmlParser.parse(_ source: String) -> XmlParseResult` executes the full pipeline synchronously without throwing |
| API-03 | `XmlParser.parseFile(at url: URL) throws -> XmlParseResult` reads file, detects encoding, delegates to `parse(_:)` |
| API-04 | `XmlParser` is stateless; each call is independent and concurrency-safe |
| API-05 | `XmlParser` and all produced types conform to `Sendable` |
| API-06 | `XmlParseResult` has `value: XmlValue?`, `ast: XmlASTNode?`, `tokens: [XmlToken]`, `diagnostics: DiagnosticCollection`, `hasErrors: Bool` |
| API-07 | `XmlParser` instantiated via `init()` with no required arguments |
| API-08 | `tokenize(_:)` is callable independently of `parse(_:)` |
| API-09 | All public types importable via single `import XmlParser` statement |
| API-10 | All public types conform to `Equatable`; two `XmlParseResult` values from same input are equal |

## 17. Data Model Reference

| ID | Expected Behavior |
|----|-------------------|
| DM-01 | `XmlValue` has exactly six cases: `document`, `element`, `text`, `cdata`, `comment`, `processingInstruction` |
| DM-02 | `XmlValue.document` carries `xmlDeclaration`, `dtd`, `prologContent`, `root`, `epilogContent` |
| DM-03 | `XmlValue.element` carries `prefix`, `localName`, `namespaceURI`, `attributes: [XmlAttribute]`, `children` |
| DM-04 | `XmlAttribute` carries `prefix`, `localName`, `namespaceURI`, `value` (entities resolved) |
| DM-05 | `XmlASTNode` carries `kind: XmlASTNodeKind`, `range: SourceRange` (half-open UTF-8 byte offsets), `children` |
| DM-06 | `SourcePosition` has `offset` (0-based UTF-8), `line` (0-based), `column` (0-based) |
| DM-07 | `Diagnostic` has `severity`, `message` (non-empty, human-readable), `range`, `code: String?` (machine-readable diagnostic code) |
| DM-08 | `Severity`: `.error` (well-formedness), `.warning` (recoverable non-standard), `.info` (informational) |
| DM-09 | `XmlASTNodeKind.error(String)` is the recovery node; always paired with at least one `.error` diagnostic |
| DM-10 | `DoctypeDeclaration.internalSubset: [DTDDeclaration]` covers element, attlist, entity, notation declarations |

## 18. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| GAP-01 | **External entity loading not supported** — `.warning` emitted; reference preserved unexpanded | Documents depending on external entities have unresolved references |
| GAP-02 | **External DTD subset not loaded** — Identifiers captured but file never fetched | External DTD declarations unavailable |
| GAP-03 | **Parameter entity expansion not performed** — `%name;` stored as-is with `.warning`; future milestone | DTD content models using `%params;` won't resolve |
| GAP-04 | **Conditional sections not supported** — `.error` if encountered in internal subset | Documents with `INCLUDE`/`IGNORE` won't parse correctly |
| GAP-05 | **No ID/IDREF validation** — Type declarations parsed but cross-references not checked | Dangling IDREFs produce no diagnostic |
| GAP-06 | **No `xml:space` propagation** — Attribute stored but semantics not applied | Consumers must check attribute manually |
| GAP-07 | **No XML serialization** — No API to serialize `XmlValue` back to XML text | Separate serializer required |
| GAP-08 | **HTML5 void elements rejected** — `<br>` without close is `.error` per XML 1.0 | HTML files produce errors for void elements |
| GAP-09 | **No input size ceiling** — Relies on depth limit (512) and OS memory model | Large inputs may consume significant memory |
| GAP-10 | **No `xml:lang` normalization** — BCP 47 validation not performed | Language-sensitive processing requires consumer handling |

## 19. Performance

| ID | Expected Behavior |
|----|-------------------|
| PF-01 | Lexing time scales linearly O(n) with input length (1KB to 1MB) |
| PF-02 | Parsing time scales linearly with token count for non-deeply-nested documents |
| PF-03 | Small document (<100 lines, <50 elements) completes full pipeline in under 5ms on Apple M-series |
| PF-04 | Medium document (1,000-5,000 elements) completes in under 50ms |
| PF-05 | Large document (10,000+ nodes) completes in under 500ms with no crash or OOM |
| PF-06 | Peak memory during parsing proportional to input; 1MB file allocates no more than 50MB |
| PF-07 | Multiple instances operate concurrently without data races or contention |
| PF-08 | Element nesting tracked with explicit counter/stack; 512-level depth causes no stack overflow, and neither does a text with 100,000 levels |
| PF-09 | Repeated `parse(_:)` calls show no memory growth across calls |
| PF-10 | `tokenize(_:)` alone completes in under 10ms for 1,000-line file (fast syntax-highlight path) |

## Review Findings & Amendments

> **Note:** All corrections and new criteria below have been integrated into their respective sections above.

### 1. Corrections

- **L-28 vs E2E-03 (Whitespace token contradiction):** RESOLVED — The lexer produces `.whitespace` tokens for ALL whitespace, including inter-attribute whitespace within tags. L-28 is CORRECTED: whitespace between tag components produces `.whitespace` tokens (not "consumed without producing tokens"). E2E-03's "no gaps" requirement is now literally satisfied — concatenating all token literals (including whitespace tokens) reproduces the original source exactly.
- **PR-10 (Unquoted attribute value):** RESOLVED — The "or" is removed. The parser ALWAYS parses unquoted attribute values with a `.warning` diagnostic: "Attribute value not quoted." The value is captured up to the next whitespace, `>` or `/>`. This is deterministic, not a choice.
- **DTD-30 (PUBLIC without SYSTEM URI):** CORRECTED — Per XML 1.0 Fifth Edition §2.8, the `ExternalID` production requires `'PUBLIC' PubidLiteral SystemLiteral`. A PUBLIC identifier without a SystemLiteral is only valid in NOTATION declarations. `<!DOCTYPE root PUBLIC "-//Example//DTD//EN">` without a SYSTEM URI produces an `.error` diagnostic: "PUBLIC external ID requires a system literal."
- **XD-10 (Unknown version):** CLARIFIED — `version="2.0"` does not match the `VersionNum` production (`'1.' [0-9]+`). This produces an `.error` diagnostic (not just a warning) per well-formedness constraint. The original `.warning` severity is upgraded to `.error`.
- **ER-18 (Invalid character ranges):** EXPANDED — The full set of invalid XML characters includes: U+0000 (null), U+0001–U+0008, U+000B, U+000C, U+000E–U+001F (control characters), U+D800–U+DFFF (surrogates), U+FFFE, U+FFFF. LR-12 covers surrogates; this criterion now covers the complete set.
- **P-16 (AST range convention):** CLARIFIED — All `SourceRange` values use half-open intervals `[start, end)` with UTF-8 byte offsets. `<root/>` has range `[0, 7)` — start offset 0 (inclusive), end offset 7 (exclusive). This matches Swift `Range<String.Index>` convention.

### 2. Missing Definitions

```swift
/// The semantic XML value tree
public enum XmlValue: Sendable, Equatable {
    /// Root document containing prolog content, root element, and epilog content
    case document(
        xmlDeclaration: XmlDeclaration?,
        dtd: DoctypeDeclaration?,
        prologContent: [XmlValue],      // Comments and PIs before root element
        root: XmlValue?,                 // The root element (may be nil on parse error)
        epilogContent: [XmlValue]        // Comments and PIs after root element
    )
    /// An element with resolved namespace information
    case element(
        prefix: String?,
        localName: String,
        namespaceURI: String?,           // Resolved namespace URI (nil = no namespace)
        attributes: [XmlAttribute],      // Ordered, preserving document order
        children: [XmlValue]
    )
    case text(String)                    // Resolved text content (entities expanded)
    case cdata(String)                   // Raw CDATA content
    case comment(String)                 // Comment body text
    case processingInstruction(target: String, data: String?)
}

public struct XmlAttribute: Sendable, Equatable {
    public let prefix: String?
    public let localName: String
    public let namespaceURI: String?     // Resolved namespace URI
    public let value: String             // Resolved value (entities expanded)
}

public struct XmlDeclaration: Sendable, Equatable {
    public let version: String           // e.g., "1.0"
    public let encoding: String?         // e.g., "UTF-8"
    public let standalone: String?       // "yes" or "no"
}

public struct DoctypeDeclaration: Sendable, Equatable {
    public let rootName: String
    public let publicId: String?
    public let systemId: String?
    public let internalSubset: [DTDDeclaration]
}

/// DTD internal subset declaration types
public enum DTDDeclaration: Sendable, Equatable {
    case element(name: String, contentSpec: String)                    // <!ELEMENT name contentSpec>
    case attlist(elementName: String, attributes: [AttlistAttribute])  // <!ATTLIST element attrs>
    case entity(name: String, value: String?, publicId: String?, systemId: String?, isParameter: Bool) // <!ENTITY name "value">
    case notation(name: String, publicId: String?, systemId: String?)  // <!NOTATION name public/system>
}

public struct AttlistAttribute: Sendable, Equatable {
    public let name: String
    public let type: String          // CDATA, ID, IDREF, NMTOKEN, etc.
    public let defaultDecl: String   // #REQUIRED, #IMPLIED, #FIXED, or default value
}

/// AST node preserving source-faithful representation
public struct XmlASTNode: Sendable, Equatable {
    public let kind: XmlASTNodeKind
    public let range: SourceRange        // Half-open UTF-8 byte offsets [start, end)
    public let children: [XmlASTNode]
}

public enum XmlASTNodeKind: Sendable, Equatable {
    case document
    case element(prefix: String?, localName: String, isSelfClosing: Bool)
    case attribute(prefix: String?, localName: String, rawValue: String)
    case text(String)
    case cdata(String)
    case comment(String)
    case processingInstruction(target: String, data: String?)
    case xmlDeclaration
    case doctype
    case dtdDeclaration
    case entityReference(name: String)   // Preserved in AST (not expanded)
    case error(String)                   // Error recovery node
}

/// Source range using UTF-8 byte offsets
public struct SourceRange: Sendable, Equatable {
    public let start: SourcePosition
    public let end: SourcePosition       // EXCLUSIVE
}

public struct SourcePosition: Sendable, Equatable {
    public let offset: Int               // UTF-8 byte offset, 0-based
    public let line: Int                 // 0-based line number
    public let column: Int               // 0-based column number
}

/// Diagnostic model
public struct Diagnostic: Sendable, Equatable {
    public let severity: Severity
    public let message: String
    public let range: SourceRange
    public let code: String?              // machine-readable diagnostic code
}

public enum Severity: Sendable, Equatable {
    case error     // Well-formedness violations (isValid = false)
    case warning   // Non-standard but recoverable (unquoted attributes, deprecated constructs)
    case info      // Informational (BOM detected, encoding notes)
}

/// XmlParseResult
public struct XmlParseResult: Sendable {
    public let value: XmlValue?          // XmlValue.document at the root
    public let ast: XmlASTNode?          // XmlASTNode.document at the root
    public let tokens: [XmlToken]        // All tokens including whitespace
    public let diagnostics: DiagnosticCollection
    public var hasErrors: Bool {
        diagnostics.hasErrors
    }
}
```

### 3. Clarifications

**P-20 — `<root></root>` vs `<root/>`:**
In `XmlValue`, these are structurally EQUIVALENT (both produce `.element` with empty `children`). In `XmlASTNode`, they are DISTINGUISHED: the `XmlASTNodeKind.element` carries `isSelfClosing: Bool` — `true` for `<root/>`, `false` for `<root></root>`. This distinction enables IDE features like auto-close-tag insertion.

**External Entity / External DTD Scope:**
External entity loading and external DTD subset loading are EXPLICITLY OUT OF SCOPE. When the parser encounters a general entity reference whose declaration includes a SYSTEM or PUBLIC identifier, it emits a `.warning` diagnostic: "External entity not supported: 'name'." The entity reference is preserved unexpanded in the text content (or as an `entityReference` AST node). External DTD subsets referenced via DOCTYPE are parsed syntactically (the SYSTEM/PUBLIC identifiers are captured in `DoctypeDeclaration`) but are NOT fetched.

**Parameter Entity Expansion:**
Parameter entities (`%name;`) in the internal DTD subset are parsed and recognized syntactically but NOT expanded in this version. A `.warning` diagnostic is emitted: "Parameter entity expansion not supported." This is a known limitation that affects DTD-heavy documents. The parameter entity reference is stored as-is.

**Conditional Sections:**
`<![ INCLUDE [ ... ]]>` and `<![ IGNORE [ ... ]]>` conditional sections (XML 1.0 §3.4) are EXPLICITLY OUT OF SCOPE. They are only legal in external DTD subsets, which are not loaded. If encountered in the internal subset (which is technically invalid XML), an `.error` diagnostic is produced.

**xml:space and xml:lang:**
The `xml:space` and `xml:lang` attributes are parsed and stored as regular attributes on elements. The parser does NOT propagate `xml:space="preserve"` semantics — it does not alter whitespace handling based on this attribute. Consumers that need whitespace preservation must check this attribute themselves.

**Depth Limit:**
The exact nesting depth limit is **512**. Elements nested 512 levels deep parse successfully. At 513 levels, the parser emits an `.error` diagnostic: "Maximum element nesting depth exceeded (512)." The parser uses a counter, not recursive call depth, for this check. It leaves out the element at level 513 with everything in it, and goes on behind it.

**Entity Reference vs Text in AST:**
For content like `hello&amp;world`, the AST produces THREE children: `text("hello")`, `entityReference("amp")`, `text("world")`. The XmlValue produces ONE text node: `text("hello&world")` with the entity fully resolved. This divergence between AST and XmlValue is by design — the AST preserves source structure, XmlValue provides resolved content.

**Namespace: Unprefixed Attributes:**
Per Namespaces in XML 1.0 §5.2, unprefixed attributes are NEVER in the default namespace. `<root xmlns="http://example.com" attr="val"/>` has `attr` in NO namespace (`namespaceURI: nil`), NOT in `http://example.com`. This is a critical rule that must be tested.

**Error Recovery Strategy:**
- Missing attribute value (PR-03): attribute is DROPPED from the element
- HTML-like invalid nesting (PR-05): parser uses "close on mismatch" — when `</b>` is encountered inside `<p>`, the `<p>` element is implicitly closed. Children parsed so far are preserved.
- Unquoted attribute value (PR-10): value is captured up to next whitespace, `>` or `/>`, with `.warning` diagnostic

**Severity Policy:**
| Category | Severity |
|---|---|
| Well-formedness violations (mismatched tags, missing required attributes, invalid characters) | `.error` |
| Non-standard constructs (unquoted attributes, `--` in comments, HTML-void-element syntax) | `.warning` |
| Informational (BOM detected, encoding auto-detected, unsupported features) | `.info` |

### 4. New Criteria

**NS-20:** `xml:` prefix rebinding prohibition — `xmlns:xml="http://wrong.example.com/"` produces `.error` diagnostic: "The 'xml' prefix must not be bound to any namespace other than 'http://www.w3.org/XML/1998/namespace'."

**NS-21:** `xmlns` URI binding prohibition — `xmlns:foo="http://www.w3.org/2000/xmlns/"` produces `.error` diagnostic: "No prefix may be bound to the namespace 'http://www.w3.org/2000/xmlns/'."

**NS-22:** Unprefixed attribute not in default namespace — `<root xmlns="http://example.com" attr="val"/>` has attribute `attr` with `namespaceURI: nil`. The default namespace applies to elements, not to unprefixed attributes.

**PR-21:** Whitespace tokens in tag — `<root  attr = "val" >` produces `.whitespace` tokens between all tag components. Token concatenation reproduces the exact source including extra spaces.

**ER-21:** External entity warning — `&external;` where `external` is declared with a SYSTEM identifier produces `.warning`: "External entity not supported: 'external'." The entity reference is preserved unexpanded.

**PE-21:** Depth limit — 512 levels of element nesting parses successfully. 513 levels produces `.error`: "Maximum element nesting depth exceeded (512)." The element at level 513 is left out with everything in it.

### 5. Resolved Questions

**RQ-1: Should `xml:space="preserve"` propagation be in scope?**
**Decision:** No. Out of scope for this version. The attribute is parsed and stored as a regular attribute on the element. The parser does NOT propagate `xml:space` semantics — it does not alter whitespace handling based on this attribute. Consumers that need whitespace preservation must check the attribute themselves. This is already codified in the §3 Clarifications and is consistent with XML 1.0 §2.10 treating `xml:space` as an application-layer concern.

**RQ-2: Should ID/IDREF cross-reference checking be available?**
**Decision:** No for this version. ID/IDREF validation is a validity constraint, not a well-formedness constraint, and is outside the stated scope. Defer to a future validity-checking milestone. If introduced later, it must be a separate post-parse API (e.g., `XmlValidator.checkIdRefs(in:)`) so it does not slow the primary parse path. The existing DTD ACs (DTD-15, DTD-16) cover parsing `ID`/`IDREF` attribute type declarations, which is the correct stopping point for this version.

**RQ-3: Should the parser accept HTML5 void elements (e.g., `<br>` without closing tag)?**
**Decision:** Reject as `.error`. This is an XML 1.0 parser, not HTML5. An unclosed `<br>` is a well-formedness violation per XML 1.0 §3.1. The severity policy is unambiguous: "Well-formedness violations → `.error`." No special-casing for HTML void element names. PR-02 already handles unclosed tags at EOF as an error with partial AST recovery — `<br>` follows the same path.

**RQ-4: Should there be a maximum input size limit?**
**Decision:** No hard-coded limit at the API level. Rely on the depth limit (512 levels) and the operating system's memory model. The correct value varies by deployment target (macOS IDE vs. constrained device). If a limit is needed in the future, add `ParseOptions.maxInputBytes: Int?` defaulting to `nil` (unlimited). The parser already handles 10,000+ nodes (PE-16) and imposes no artificial ceiling.

**RQ-5: Should line/column positions be 0-based or 1-based?**
**Decision:** 0-based for both line and column, matching the ParserCore `SourcePosition` convention and the Language Server Protocol (LSP). Display layers add 1 when presenting positions to humans (e.g., "line 5, column 12" in UI corresponds to `line: 4, column: 11` internally).

**RQ-6: Should parameter entity expansion in the internal subset be a future milestone?**
**Decision:** Yes. Explicitly tracked as a future milestone. Add an AC testing the current `.warning` diagnostic for `%param;` encountered in the internal subset (to ensure the current limitation has a passing test, not just prose documentation). The milestone scope should be limited to simple text-value expansion (`%name;` → literal string replacement) within attribute defaults and content models. Recursive and markup-generating parameter entity expansion is deferred to a subsequent milestone due to the complexity of two-pass parsing.
