import ParserCore

// MARK: - Internal Types

struct RtfDestination: Sendable {
    enum Kind: Sendable {
        case body, fontTable, colorTable, stylesheet, info
        case header(RtfHeaderFooterKind), footer(RtfHeaderFooterKind)
        case footnote, annotation, picture, object, unknown
    }

    var kind: Kind = .body

    var isBody: Bool {
        if case .body = kind { return true }
        return false
    }
}

struct RtfFormatState: Sendable {
    var charFormat: RtfCharacterFormat = .default
    var charFormatIndices: RtfCharacterFormatIndices = .default
    var paraFormat: RtfParagraphFormat = .default
    var destination: RtfDestination = RtfDestination()
}

// MARK: - Main Parsing

extension RtfParser {

    func parseDocument(_ state: inout ParserState) -> (RtfDocument, RtfASTNode?) {
        var formatStack: [RtfFormatState] = []
        var currentFormat = RtfFormatState()
        var runs: [RtfTextRun] = []
        var blocks: [RtfBlock] = []
        var astChildren: [RtfASTNode] = []
        var defaultFontIndex: Int? = nil

        // Parsed tables
        var fontTable = RtfFontTable(entries: [])
        var colorTable = RtfColorTable(colors: [])
        var stylesheet = RtfStylesheet(styles: [])
        var metadata: RtfDocumentMetadata? = nil
        var headers: [RtfHeaderFooter] = []
        var footers: [RtfHeaderFooter] = []

        // Table state
        var inTable = false
        var tableRows: [RtfTableRow] = []
        var currentCells: [RtfTableCell] = []
        var cellWidths: [Double] = []
        var currentCellRuns: [RtfTextRun] = []
        var rowHeight: Double? = nil

        let docStart = state.isAtEnd ? SourceRange.empty.start : state.currentToken.range.start

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .groupOpen:
                state.advance()
                state.depth += 1

                if state.depth > Self.maxDepth {
                    state.diagnostics.append(.error(
                        "Maximum nesting depth (\(Self.maxDepth)) exceeded",
                        at: token.range,
                        code: RtfDiagnosticCode.maxDepthExceeded.rawValue
                    ))
                    skipGroup(&state)
                    continue
                }

                // Push current format state
                formatStack.append(currentFormat)

                // Detect destination from the next token
                if !state.isAtEnd {
                    detectDestination(&state, currentFormat: &currentFormat, astChildren: &astChildren)
                }

                // After detection, check if this is a known destination to parse
                switch currentFormat.destination.kind {
                case .fontTable:
                    let entries = parseFontTable(&state)
                    fontTable = RtfFontTable(entries: entries)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .colorTable:
                    let colors = parseColorTable(&state)
                    colorTable = RtfColorTable(colors: colors)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .stylesheet:
                    let styles = parseStylesheet(&state)
                    stylesheet = RtfStylesheet(styles: styles)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .info:
                    metadata = parseInfo(&state)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .picture:
                    let pic = parsePicture(&state)
                    if inTable {
                        // Embedded picture in a table cell — just skip for now
                    } else {
                        // Attach to current paragraph as embedded content
                        // For simplicity, flush runs as a paragraph with the picture
                        let para = RtfParagraph(runs: runs, format: currentFormat.paraFormat, embeddedContent: [pic])
                        blocks.append(.paragraph(para))
                        runs = []
                    }
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .object:
                    let obj = parseObject(&state)
                    if !inTable {
                        let para = RtfParagraph(runs: runs, format: currentFormat.paraFormat, embeddedContent: [obj])
                        blocks.append(.paragraph(para))
                        runs = []
                    }
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .header(let kind):
                    let hdr = parseHeaderFooter(&state, kind: kind)
                    headers.append(hdr)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .footer(let kind):
                    let ftr = parseHeaderFooter(&state, kind: kind)
                    footers.append(ftr)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .footnote:
                    let fn = parseFootnote(&state)
                    blocks.append(.footnote(fn))
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .annotation:
                    skipToGroupClose(&state)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .unknown:
                    state.diagnostics.append(.info(
                        "Skipped unknown destination",
                        at: state.currentToken.range,
                        code: RtfDiagnosticCode.skippedUnknownDestination.rawValue
                    ))
                    skipToGroupClose(&state)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .body:
                    break // Continue normal processing
                }

            case .groupClose:
                state.advance()
                if formatStack.isEmpty {
                    state.diagnostics.append(.error(
                        "Unmatched closing brace",
                        at: token.range,
                        code: RtfDiagnosticCode.unmatchedClosingBrace.rawValue
                    ))
                } else {
                    let restored = formatStack.removeLast()
                    state.depth -= 1
                    // Only restore format when closing an inner group. When closing
                    // the outermost document group (depth now 0) we keep the active
                    // format so the final paragraph flush uses the correct state.
                    if state.depth > 0 {
                        currentFormat = restored
                    }
                }

            case .controlWord(let name, let param):
                state.advance()
                let astNode = makeASTNode(kind: .controlWord(name, param), range: token.range)
                astChildren.append(astNode)

                // Handle table control words in the main loop
                switch name {
                case "trowd":
                    inTable = true
                    cellWidths = []
                    rowHeight = nil
                    continue

                case "cellx":
                    if let p = param {
                        cellWidths.append(Double(p) / 20.0)
                    }
                    continue

                case "trrh":
                    rowHeight = param.map { Double($0) / 20.0 }
                    continue

                case "cell":
                    // Flush current runs into a cell
                    let cellIndex = currentCells.count
                    let cellWidth: Double?
                    if cellIndex < cellWidths.count {
                        // cellx values are cumulative; compute individual width
                        let prev = cellIndex > 0 ? cellWidths[cellIndex - 1] : 0
                        cellWidth = cellWidths[cellIndex] - prev
                    } else {
                        cellWidth = nil
                    }
                    // In table mode, use currentCellRuns
                    let cellPara = RtfParagraph(runs: inTable ? currentCellRuns : runs, format: currentFormat.paraFormat)
                    currentCells.append(RtfTableCell(paragraphs: [cellPara], width: cellWidth))
                    if inTable {
                        currentCellRuns = []
                    } else {
                        runs = []
                    }
                    continue

                case "row":
                    // Flush current row
                    let row = RtfTableRow(cells: currentCells, height: rowHeight)
                    tableRows.append(row)
                    currentCells = []
                    cellWidths = []
                    rowHeight = nil

                    // Check if next meaningful token starts another row
                    if !state.isAtEnd, case .controlWord("trowd", _) = state.currentToken.kind {
                        // More rows coming — continue
                        continue
                    } else {
                        // End of table — flush
                        let table = RtfTable(rows: tableRows)
                        blocks.append(.table(table))
                        tableRows = []
                        inTable = false
                        continue
                    }

                case "intbl":
                    inTable = true
                    continue

                default:
                    // Delegate to handleControlWord for formatting/paragraph
                    handleControlWord(
                        name: name,
                        param: param,
                        token: token,
                        currentFormat: &currentFormat,
                        runs: &runs,
                        blocks: &blocks,
                        defaultFontIndex: &defaultFontIndex,
                        state: &state,
                        inTable: inTable,
                        currentCellRuns: &currentCellRuns
                    )
                }

            case .controlSymbol(let ch):
                state.advance()
                let astNode = makeASTNode(kind: .controlSymbol(ch), range: token.range)
                astChildren.append(astNode)
                handleControlSymbol(
                    ch: ch,
                    token: token,
                    currentFormat: &currentFormat,
                    runs: &runs
                )

            case .text(let text):
                state.advance()
                if currentFormat.destination.isBody {
                    let run = RtfTextRun(
                        text: text,
                        format: currentFormat.charFormat,
                        formatIndices: currentFormat.charFormatIndices
                    )
                    if inTable {
                        currentCellRuns.append(run)
                    } else {
                        runs.append(run)
                    }
                    let astNode = makeASTNode(kind: .text, range: token.range)
                    astChildren.append(astNode)
                }

            case .hexByte(let value):
                state.advance()
                if currentFormat.destination.isBody {
                    let ch = String(UnicodeScalar(value))
                    let run = RtfTextRun(
                        text: ch,
                        format: currentFormat.charFormat,
                        formatIndices: currentFormat.charFormatIndices
                    )
                    if inTable {
                        currentCellRuns.append(run)
                    } else {
                        runs.append(run)
                    }
                    let astNode = makeASTNode(kind: .hexByte, range: token.range)
                    astChildren.append(astNode)
                }

            case .binaryData:
                state.advance()
                let astNode = makeASTNode(kind: .binaryData, range: token.range)
                astChildren.append(astNode)

            case .newline:
                // RTF newlines are generally ignored (they're formatting-only in the source)
                state.advance()

            case .eof:
                break
            }
        }

        // Flush remaining table state
        if !currentCells.isEmpty {
            let row = RtfTableRow(cells: currentCells, height: rowHeight)
            tableRows.append(row)
        }
        if !tableRows.isEmpty {
            let table = RtfTable(rows: tableRows)
            blocks.append(.table(table))
        }

        // Flush remaining runs as a final paragraph
        if !runs.isEmpty {
            let para = RtfParagraph(runs: runs, format: currentFormat.paraFormat)
            blocks.append(.paragraph(para))
            runs = []
        }

        // Emit unclosed group diagnostics
        if state.depth > 0 {
            let eofRange = state.currentToken.range
            for _ in 0..<state.depth {
                state.diagnostics.append(.error(
                    "Unclosed group at end of document",
                    at: eofRange,
                    code: RtfDiagnosticCode.unclosedGroup.rawValue
                ))
            }
        }

        let docEnd = state.currentToken.range.end
        let docRange = SourceRange(start: docStart, end: docEnd)

        // Resolve font names and colors on text runs
        let resolvedBlocks = resolveIndices(blocks: blocks, fontTable: fontTable, colorTable: colorTable, diagnostics: &state.diagnostics)

        let document = RtfDocument(
            metadata: metadata,
            fontTable: fontTable,
            colorTable: colorTable,
            stylesheet: stylesheet,
            defaultFontIndex: defaultFontIndex,
            body: resolvedBlocks,
            headers: headers,
            footers: footers
        )

        let ast = RtfASTNode(kind: .document, range: docRange, children: astChildren)

        return (document, ast)
    }

    // MARK: - Index Resolution

    /// Resolves font indices and color indices on text runs to actual font names and colors.
    private func resolveIndices(blocks: [RtfBlock], fontTable: RtfFontTable, colorTable: RtfColorTable, diagnostics: inout DiagnosticCollection) -> [RtfBlock] {
        var result: [RtfBlock] = []
        result.reserveCapacity(blocks.count)
        for block in blocks {
            switch block {
            case .paragraph(let para):
                result.append(.paragraph(resolveParagraph(para, fontTable: fontTable, colorTable: colorTable, diagnostics: &diagnostics)))
            case .table(let table):
                var resolvedRows: [RtfTableRow] = []
                for row in table.rows {
                    var resolvedCells: [RtfTableCell] = []
                    for cell in row.cells {
                        var resolvedParas: [RtfParagraph] = []
                        for para in cell.paragraphs {
                            resolvedParas.append(resolveParagraph(para, fontTable: fontTable, colorTable: colorTable, diagnostics: &diagnostics))
                        }
                        resolvedCells.append(RtfTableCell(paragraphs: resolvedParas, width: cell.width, borders: cell.borders))
                    }
                    resolvedRows.append(RtfTableRow(cells: resolvedCells, height: row.height))
                }
                result.append(.table(RtfTable(rows: resolvedRows)))
            case .footnote(let para):
                result.append(.footnote(resolveParagraph(para, fontTable: fontTable, colorTable: colorTable, diagnostics: &diagnostics)))
            default:
                result.append(block)
            }
        }
        return result
    }

    private func resolveParagraph(_ para: RtfParagraph, fontTable: RtfFontTable, colorTable: RtfColorTable, diagnostics: inout DiagnosticCollection) -> RtfParagraph {
        var resolvedRuns: [RtfTextRun] = []
        resolvedRuns.reserveCapacity(para.runs.count)
        for run in para.runs {
            var format = run.format
            if let fontIdx = run.formatIndices.fontIndex {
                if let name = fontTable.fontName(at: fontIdx) {
                    format.fontName = name
                } else if let range = run.formatIndices.fontIndexRange {
                    diagnostics.append(.warning(
                        "Font index \(fontIdx) not found in font table",
                        at: range,
                        code: RtfDiagnosticCode.unresolvedFontIndex.rawValue
                    ))
                }
            }
            if let fgIdx = run.formatIndices.foregroundColorIndex {
                if let color = colorTable.color(at: fgIdx) {
                    format.foregroundColor = color
                } else if let range = run.formatIndices.foregroundColorIndexRange {
                    diagnostics.append(.warning(
                        "Color index \(fgIdx) not found in color table",
                        at: range,
                        code: RtfDiagnosticCode.unresolvedColorIndex.rawValue
                    ))
                }
            }
            if let bgIdx = run.formatIndices.backgroundColorIndex {
                if let color = colorTable.color(at: bgIdx) {
                    format.backgroundColor = color
                } else if let range = run.formatIndices.backgroundColorIndexRange {
                    diagnostics.append(.warning(
                        "Color index \(bgIdx) not found in color table",
                        at: range,
                        code: RtfDiagnosticCode.unresolvedColorIndex.rawValue
                    ))
                }
            }
            resolvedRuns.append(RtfTextRun(text: run.text, format: format, formatIndices: run.formatIndices))
        }
        return RtfParagraph(runs: resolvedRuns, format: para.format, embeddedContent: para.embeddedContent)
    }

    // MARK: - Control Word Handling

    private func handleControlWord(
        name: String,
        param: Int?,
        token: RtfToken,
        currentFormat: inout RtfFormatState,
        runs: inout [RtfTextRun],
        blocks: inout [RtfBlock],
        defaultFontIndex: inout Int?,
        state: inout ParserState,
        inTable: Bool,
        currentCellRuns: inout [RtfTextRun]
    ) {
        switch name {
        // Character formatting toggles
        case "b":
            currentFormat.charFormat.bold = (param ?? 1) != 0
        case "i":
            currentFormat.charFormat.italic = (param ?? 1) != 0
        case "ul":
            currentFormat.charFormat.underline = (param ?? 1) != 0 ? .single : .none
        case "uld":
            currentFormat.charFormat.underline = .dotted
        case "uldash":
            currentFormat.charFormat.underline = .dash
        case "uldb":
            currentFormat.charFormat.underline = .double
        case "ulwave":
            currentFormat.charFormat.underline = .wave
        case "ulw":
            currentFormat.charFormat.underline = .word
        case "ulnone":
            currentFormat.charFormat.underline = .none
        case "strike":
            currentFormat.charFormat.strikethrough = (param ?? 1) != 0
        case "super":
            currentFormat.charFormat.superscript = (param ?? 1) != 0
            if (param ?? 1) != 0 { currentFormat.charFormat.subscript = false }
        case "sub":
            currentFormat.charFormat.subscript = (param ?? 1) != 0
            if (param ?? 1) != 0 { currentFormat.charFormat.superscript = false }
        case "nosupersub":
            currentFormat.charFormat.superscript = false
            currentFormat.charFormat.subscript = false
        case "scaps":
            currentFormat.charFormat.smallCaps = (param ?? 1) != 0
        case "caps":
            currentFormat.charFormat.allCaps = (param ?? 1) != 0

        // Font size
        case "fs":
            if let p = param {
                currentFormat.charFormat.fontSize = Double(p)
            }

        // Font index
        case "f":
            if let p = param {
                currentFormat.charFormatIndices.fontIndex = p
                currentFormat.charFormatIndices.fontIndexRange = token.range
            }

        // Color indices
        case "cf":
            if let p = param {
                currentFormat.charFormatIndices.foregroundColorIndex = p
                currentFormat.charFormatIndices.foregroundColorIndexRange = token.range
            }
        case "cb", "highlight":
            if let p = param {
                currentFormat.charFormatIndices.backgroundColorIndex = p
                currentFormat.charFormatIndices.backgroundColorIndexRange = token.range
            }

        // Paragraph formatting
        case "ql":
            currentFormat.paraFormat.alignment = .left
        case "qr":
            currentFormat.paraFormat.alignment = .right
        case "qc":
            currentFormat.paraFormat.alignment = .center
        case "qj":
            currentFormat.paraFormat.alignment = .justify
        case "fi":
            if let p = param {
                currentFormat.paraFormat.firstLineIndent = Double(p) / 20.0
            }
        case "li":
            if let p = param {
                currentFormat.paraFormat.leftIndent = Double(p) / 20.0
            }
        case "ri":
            if let p = param {
                currentFormat.paraFormat.rightIndent = Double(p) / 20.0
            }
        case "sb":
            if let p = param {
                currentFormat.paraFormat.spaceBefore = Double(p) / 20.0
            }
        case "sa":
            if let p = param {
                currentFormat.paraFormat.spaceAfter = Double(p) / 20.0
            }
        case "s":
            if let p = param {
                currentFormat.paraFormat.styleIndex = p
            }

        // Reset character format
        case "plain":
            currentFormat.charFormat = .default
            currentFormat.charFormatIndices = .default

        // Reset paragraph format
        case "pard":
            currentFormat.paraFormat = .default

        // Paragraph break
        case "par":
            if inTable {
                // In table mode, \par creates a line break within the cell
                let run = RtfTextRun(
                    text: "\n",
                    format: currentFormat.charFormat,
                    formatIndices: currentFormat.charFormatIndices
                )
                currentCellRuns.append(run)
            } else {
                let para = RtfParagraph(runs: runs, format: currentFormat.paraFormat)
                blocks.append(.paragraph(para))
                runs = []
            }

        // Line break (soft return) — add newline character to current runs
        case "line":
            if currentFormat.destination.isBody {
                let run = RtfTextRun(
                    text: "\n",
                    format: currentFormat.charFormat,
                    formatIndices: currentFormat.charFormatIndices
                )
                if inTable {
                    currentCellRuns.append(run)
                } else {
                    runs.append(run)
                }
            }

        // Tab
        case "tab":
            if currentFormat.destination.isBody {
                let run = RtfTextRun(
                    text: "\t",
                    format: currentFormat.charFormat,
                    formatIndices: currentFormat.charFormatIndices
                )
                if inTable {
                    currentCellRuns.append(run)
                } else {
                    runs.append(run)
                }
            }

        // Page break
        case "page":
            if !runs.isEmpty {
                let para = RtfParagraph(runs: runs, format: currentFormat.paraFormat)
                blocks.append(.paragraph(para))
                runs = []
            }
            blocks.append(.pageBreak)

        // Default font
        case "deff":
            if let p = param {
                defaultFontIndex = p
            }

        // RTF version — just skip
        case "rtf":
            break

        // ANSI code page — just skip
        case "ansi", "mac", "pc", "pca":
            break

        // Unicode
        case "uc":
            // Unicode skip count — will be handled more fully later
            break
        case "u":
            // Unicode character
            if let p = param, currentFormat.destination.isBody {
                let scalar = unicodeScalar(p) ?? "\u{FFFD}"
                let run = RtfTextRun(
                    text: String(scalar),
                    format: currentFormat.charFormat,
                    formatIndices: currentFormat.charFormatIndices
                )
                if inTable {
                    currentCellRuns.append(run)
                } else {
                    runs.append(run)
                }
            }

        default:
            if !RtfKnownControlWords.all.contains(name) {
                state.diagnostics.append(.warning(
                    "Unknown control word: \\\(name)",
                    at: token.range,
                    code: RtfDiagnosticCode.unknownControlWord.rawValue
                ))
            }
        }
    }

    // MARK: - Control Symbol Handling

    private func handleControlSymbol(
        ch: Character,
        token: RtfToken,
        currentFormat: inout RtfFormatState,
        runs: inout [RtfTextRun]
    ) {
        guard currentFormat.destination.isBody else { return }

        let text: String?
        switch ch {
        case "~":   text = "\u{00A0}" // Non-breaking space
        case "-":   text = "\u{00AD}" // Optional hyphen (soft hyphen)
        case "_":   text = "\u{2011}" // Non-breaking hyphen
        case "{":   text = "{"
        case "}":   text = "}"
        case "\\":  text = "\\"
        default:     text = nil
        }

        if let text {
            let run = RtfTextRun(
                text: text,
                format: currentFormat.charFormat,
                formatIndices: currentFormat.charFormatIndices
            )
            runs.append(run)
        }
    }

    // MARK: - Destination Detection

    private func detectDestination(
        _ state: inout ParserState,
        currentFormat: inout RtfFormatState,
        astChildren: inout [RtfASTNode]
    ) {
        let token = state.currentToken

        // Check for \* (ignorable destination marker)
        if case .controlSymbol(let ch) = token.kind, ch == "*" {
            state.advance()
            // The next token should be a control word with the actual destination name
            guard !state.isAtEnd, case .controlWord(let name, _) = state.currentToken.kind else {
                return
            }
            state.advance()
            if let kind = mapDestination(name) {
                currentFormat.destination.kind = kind
            } else {
                currentFormat.destination.kind = .unknown
            }
            return
        }

        // Check for direct destination control words
        if case .controlWord(let name, let param) = token.kind {
            if let kind = mapDestination(name) {
                currentFormat.destination.kind = kind
                state.advance()
                let astNode = makeASTNode(kind: .controlWord(name, param), range: token.range)
                astChildren.append(astNode)
            } else if name == "rtf" {
                // \rtf is the document group — stay in body
                state.advance()
                let astNode = makeASTNode(kind: .controlWord(name, param), range: token.range)
                astChildren.append(astNode)
            }
        }
    }

    private func mapDestination(_ name: String) -> RtfDestination.Kind? {
        switch name {
        case "fonttbl":     return .fontTable
        case "colortbl":    return .colorTable
        case "stylesheet":  return .stylesheet
        case "info":        return .info
        case "header":      return .header(.header)
        case "headerf":     return .header(.headerFirst)
        case "headerl":     return .header(.headerLeft)
        case "headerr":     return .header(.headerRight)
        case "footer":      return .footer(.footer)
        case "footerf":     return .footer(.footerFirst)
        case "footerl":     return .footer(.footerLeft)
        case "footerr":     return .footer(.footerRight)
        case "footnote":    return .footnote
        case "annotation":  return .annotation
        case "pict":        return .picture
        case "object":      return .object
        default:            return nil
        }
    }

    // MARK: - Skip Group

    private func skipGroup(_ state: inout ParserState) {
        var depth = 1
        while !state.isAtEnd && depth > 0 {
            let token = state.currentToken
            state.advance()
            switch token.kind {
            case .groupOpen:  depth += 1
            case .groupClose: depth -= 1
            default: break
            }
        }
        // Adjust the parser depth to account for the group we just skipped
        state.depth -= 1
    }

    // MARK: - Close Group Helper

    /// Consumes a closing `}` if present and restores the previous format state from the stack.
    private func closeGroup(_ state: inout ParserState, formatStack: inout [RtfFormatState], currentFormat: inout RtfFormatState) {
        if !state.isAtEnd, case .groupClose = state.currentToken.kind {
            state.advance()
        }
        if !formatStack.isEmpty {
            currentFormat = formatStack.removeLast()
            state.depth -= 1
        }
    }

    // MARK: - AST Helper

    func makeASTNode(kind: RtfASTNodeKind, range: SourceRange, children: [RtfASTNode] = []) -> RtfASTNode {
        RtfASTNode(kind: kind, range: range, children: children)
    }
}
