import ParserCore

// MARK: - Internal Types

struct RtfDestination: Sendable {
    enum Kind: Sendable {
        case body, fontTable, colorTable, stylesheet, info
        case header(RtfHeaderFooterKind), footer(RtfHeaderFooterKind)
        case footnote, annotation, picture, object, nestedTableBreak, unknown
    }

    var kind: Kind = .body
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
        // The text that is read, and the texts around it: the body waits while a footnote is read
        var flow = RtfTextFlow()
        var outerFlows: [RtfTextFlow] = []
        var astChildren: [RtfASTNode] = []
        var defaultFontIndex: Int? = nil

        // Parsed tables
        var fontTable = RtfFontTable(entries: [])
        var colorTable = RtfColorTable(colors: [])
        var stylesheet = RtfStylesheet(styles: [])
        var metadata: RtfDocumentMetadata? = nil
        var headers: [RtfHeaderFooter] = []
        var footers: [RtfHeaderFooter] = []

        /// Adds a node for a token of the body.
        func addNode(_ kind: RtfASTNodeKind, _ token: RtfToken) {
            guard outerFlows.isEmpty else { return }
            astChildren.append(makeASTNode(kind: kind, range: token.range))
        }

        /// Ends a header, footer or footnote, and goes on with the text around it.
        func closeFlow() {
            flow.finish(format: currentFormat)
            switch flow.destination {
            case .header(let kind):
                headers.append(RtfHeaderFooter(kind: kind, paragraphs: flow.paragraphs))
                flow = outerFlows.removeLast()
            case .footer(let kind):
                footers.append(RtfHeaderFooter(kind: kind, paragraphs: flow.paragraphs))
                flow = outerFlows.removeLast()
            default:
                let footnote = flow.joinedParagraph
                flow = outerFlows.removeLast()
                flow.append(footnote: footnote)
            }
        }

        let docStart = state.isAtEnd ? SourceRange.empty.start : state.currentToken.range.start

        while !state.isAtEnd {
            let token = state.currentToken

            if let text = state.readText() {
                if let kind = astKind(ofText: token) { addNode(kind, token) }
                flow.append(text, format: currentFormat)
                continue
            }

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
                if !state.isAtEnd, let word = detectDestination(&state, currentFormat: &currentFormat) {
                    if case .controlWord(let name, let param) = word.kind { addNode(.controlWord(name, param), word) }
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
                    flow.append(parsePicture(&state), format: currentFormat)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .object:
                    flow.append(parseObject(&state), format: currentFormat)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .header, .footer, .footnote:
                    // A text of its own up to the end of this group. It begins with the default format
                    outerFlows.append(flow)
                    flow = RtfTextFlow(destination: currentFormat.destination.kind, depth: state.depth)
                    currentFormat = RtfFormatState()
                    continue

                case .annotation, .nestedTableBreak:
                    skipGroupContent(&state)
                    closeGroup(&state, formatStack: &formatStack, currentFormat: &currentFormat)
                    continue

                case .unknown:
                    state.diagnostics.append(.info(
                        "Skipped unknown destination",
                        at: state.currentToken.range,
                        code: RtfDiagnosticCode.skippedUnknownDestination.rawValue
                    ))
                    skipGroupContent(&state)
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
                    if state.depth == flow.depth { closeFlow() }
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
                addNode(.controlWord(name, param), token)
                handleControlWord(
                    name: name,
                    param: param,
                    token: token,
                    currentFormat: &currentFormat,
                    flow: &flow,
                    defaultFontIndex: &defaultFontIndex,
                    state: &state
                )

            case .controlSymbol(let ch):
                state.advance()
                addNode(.controlSymbol(ch), token)
                // A backslash at the end of a line is the same as \par
                if ch == "\n" || ch == "\r" { flow.endParagraph(format: currentFormat) }

            case .text, .hexByte:
                state.advance() // `readText` has read them

            case .binaryData:
                state.advance()
                addNode(.binaryData, token)

            case .newline:
                // RTF newlines are generally ignored (they're formatting-only in the source)
                state.advance()

            case .eof:
                break
            }
        }

        // End the texts that are still open
        while !outerFlows.isEmpty { closeFlow() }
        flow.finish(format: currentFormat)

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
        let resolvedBlocks = resolveIndices(blocks: flow.blocks, fontTable: fontTable, colorTable: colorTable, diagnostics: &state.diagnostics)
        let resolvedHeaders = resolveIndices(headers, fontTable: fontTable, colorTable: colorTable, diagnostics: &state.diagnostics)
        let resolvedFooters = resolveIndices(footers, fontTable: fontTable, colorTable: colorTable, diagnostics: &state.diagnostics)

        let document = RtfDocument(
            metadata: metadata,
            fontTable: fontTable,
            colorTable: colorTable,
            stylesheet: stylesheet,
            defaultFontIndex: defaultFontIndex,
            body: resolvedBlocks,
            headers: resolvedHeaders,
            footers: resolvedFooters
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

    private func resolveIndices(_ headers: [RtfHeaderFooter], fontTable: RtfFontTable, colorTable: RtfColorTable, diagnostics: inout DiagnosticCollection) -> [RtfHeaderFooter] {
        var result: [RtfHeaderFooter] = []
        for header in headers {
            var paragraphs: [RtfParagraph] = []
            for paragraph in header.paragraphs {
                paragraphs.append(resolveParagraph(paragraph, fontTable: fontTable, colorTable: colorTable, diagnostics: &diagnostics))
            }
            result.append(RtfHeaderFooter(kind: header.kind, paragraphs: paragraphs))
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
                } else if !colorTable.isAutomatic(at: fgIdx), let range = run.formatIndices.foregroundColorIndexRange {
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
                } else if !colorTable.isAutomatic(at: bgIdx), let range = run.formatIndices.backgroundColorIndexRange {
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
        flow: inout RtfTextFlow,
        defaultFontIndex: inout Int?,
        state: inout ParserState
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
            flow.resetParagraph()

        // Paragraph break
        case "par":
            flow.endParagraph(format: currentFormat)

        // End of a section, and of its last paragraph
        case "sect":
            flow.endSection(format: currentFormat)

        // Line break (soft return) — add newline character to current runs
        case "line":
            flow.append("\n", format: currentFormat)

        // Tab
        case "tab":
            flow.append("\t", format: currentFormat)

        // Page break
        case "page":
            flow.appendPageBreak(format: currentFormat)

        // Tables
        case "trowd":
            flow.beginRow()
        case "intbl":
            flow.enterTable()
        case "itap":
            flow.setTableLevel(param ?? 1)
        case "cellx":
            if let p = param {
                flow.addCellBorder(at: Double(p) / 20.0)
            }
        case "trrh":
            flow.setRowHeight(param.map { Double($0) / 20.0 })
        case "lastrow":
            flow.markLastRow()
        case "cell":
            flow.endCell(format: currentFormat)
        case "nestcell":
            // The model has no tables inside of a cell, so each of their cells is a line
            flow.append("\n", format: currentFormat)
        case "row":
            flow.endRow()

        // Default font
        case "deff":
            if let p = param {
                defaultFontIndex = p
            }

        // RTF version — just skip
        case "rtf":
            break

        // Character sets — `RtfTextDecoder` reads them
        case "ansi", "mac", "pc", "pca":
            break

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

    // MARK: - Destination Detection

    /// Consumes the word that names the destination of a group, and returns it, unless it stands behind a `\*`.
    private func detectDestination(_ state: inout ParserState, currentFormat: inout RtfFormatState) -> RtfToken? {
        let token = state.currentToken

        // Check for \* (ignorable destination marker)
        if case .controlSymbol(let ch) = token.kind, ch == "*" {
            state.advance()
            // The next token should be a control word with the actual destination name
            guard !state.isAtEnd, case .controlWord(let name, _) = state.currentToken.kind else {
                return nil
            }
            state.advance()
            if let kind = mapDestination(name) {
                currentFormat.destination.kind = kind
            } else {
                currentFormat.destination.kind = .unknown
            }
            return nil
        }

        // Check for direct destination control words
        if case .controlWord(let name, _) = token.kind {
            if let kind = mapDestination(name) {
                currentFormat.destination.kind = kind
                state.advance()
                return token
            } else if name == "rtf" {
                // \rtf is the document group — stay in body
                state.advance()
                return token
            }
        }
        return nil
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
        case "nonesttables": return .nestedTableBreak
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

    /// The kind of node for a token that is a text.
    private func astKind(ofText token: RtfToken) -> RtfASTNodeKind? {
        switch token.kind {
        case .text: .text
        case .hexByte: .hexByte
        case .controlWord(let name, let param): .controlWord(name, param)
        case .controlSymbol(let ch): .controlSymbol(ch)
        default: nil
        }
    }

    func makeASTNode(kind: RtfASTNodeKind, range: SourceRange, children: [RtfASTNode] = []) -> RtfASTNode {
        RtfASTNode(kind: kind, range: range, children: children)
    }
}
