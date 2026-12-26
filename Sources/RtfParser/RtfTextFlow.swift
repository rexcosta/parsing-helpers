import ParserCore

/// One text of a document: the body, a header, a footer or a footnote. Collects paragraphs and tables.
struct RtfTextFlow: Sendable {
    let destination: RtfDestination.Kind
    /// The depth of the group that holds the text.
    let depth: Int

    private(set) var blocks: [RtfBlock] = []
    private var runs: [RtfTextRun] = []

    // Table state
    private var inTable = false
    private var tableRows: [RtfTableRow] = []
    private var currentCells: [RtfTableCell] = []
    private var cellWidths: [Double] = []
    private var currentCellRuns: [RtfTextRun] = []
    private var rowHeight: Double? = nil

    init(destination: RtfDestination.Kind = .body, depth: Int = 0) {
        self.destination = destination
        self.depth = depth
    }

    // MARK: - Paragraphs

    mutating func append(_ text: String, format: RtfFormatState) {
        guard !text.isEmpty else { return }
        let run = RtfTextRun(text: text, format: format.charFormat, formatIndices: format.charFormatIndices)
        if inTable {
            currentCellRuns.append(run)
        } else {
            runs.append(run)
        }
    }

    mutating func endParagraph(format: RtfFormatState) {
        if inTable {
            // In table mode, \par creates a line break within the cell
            append("\n", format: format)
        } else {
            blocks.append(.paragraph(RtfParagraph(runs: runs, format: format.paraFormat)))
            runs = []
        }
    }

    mutating func endSection(format: RtfFormatState) {
        flushRuns(format: format)
    }

    mutating func appendPageBreak(format: RtfFormatState) {
        flushRuns(format: format)
        blocks.append(.pageBreak)
    }

    mutating func append(_ content: RtfEmbeddedContent, format: RtfFormatState) {
        // Embedded content in a table cell — just skip for now
        guard !inTable else { return }
        // Attach to current paragraph as embedded content
        // For simplicity, flush runs as a paragraph with the content
        blocks.append(.paragraph(RtfParagraph(runs: runs, format: format.paraFormat, embeddedContent: [content])))
        runs = []
    }

    mutating func append(footnote: RtfParagraph) {
        blocks.append(.footnote(footnote))
    }

    private mutating func flushRuns(format: RtfFormatState) {
        guard !runs.isEmpty else { return }
        blocks.append(.paragraph(RtfParagraph(runs: runs, format: format.paraFormat)))
        runs = []
    }

    // MARK: - Tables

    /// Begins the definition of a row.
    mutating func beginRow() {
        inTable = true
        cellWidths = []
        rowHeight = nil
    }

    /// The text that follows stands in a cell.
    mutating func enterTable() {
        inTable = true
    }

    /// Adds the right border of a cell, in points from the left end of the row.
    mutating func addCellBorder(at position: Double) {
        cellWidths.append(position)
    }

    mutating func setRowHeight(_ height: Double?) {
        rowHeight = height
    }

    mutating func endCell(format: RtfFormatState) {
        let index = currentCells.count
        // cellx values are cumulative; compute individual width
        let width = index < cellWidths.count ? cellWidths[index] - (index > 0 ? cellWidths[index - 1] : 0) : nil
        // In table mode, use currentCellRuns
        let paragraph = RtfParagraph(runs: inTable ? currentCellRuns : runs, format: format.paraFormat)
        currentCells.append(RtfTableCell(paragraphs: [paragraph], width: width))
        if inTable {
            currentCellRuns = []
        } else {
            runs = []
        }
    }

    mutating func endRow(anotherFollows: Bool) {
        tableRows.append(RtfTableRow(cells: currentCells, height: rowHeight))
        currentCells = []
        cellWidths = []
        rowHeight = nil
        guard !anotherFollows else { return }
        flushTable()
        inTable = false
    }

    private mutating func flushTable() {
        guard !tableRows.isEmpty else { return }
        blocks.append(.table(RtfTable(rows: tableRows)))
        tableRows = []
    }

    // MARK: - End

    /// Ends the table and the paragraph that are still open.
    mutating func finish(format: RtfFormatState) {
        if !currentCells.isEmpty { endRow(anotherFollows: true) }
        flushTable()
        flushRuns(format: format)
    }

    /// All paragraphs, for a header or footer. These have no tables, so a cell with text is a paragraph.
    var paragraphs: [RtfParagraph] {
        blocks.flatMap { block -> [RtfParagraph] in
            switch block {
            case .paragraph(let paragraph), .footnote(let paragraph):
                [paragraph]
            case .table(let table):
                table.rows.flatMap(\.cells).flatMap(\.paragraphs).filter { !$0.runs.isEmpty }
            default:
                []
            }
        }
    }

    /// All paragraphs in one, with line breaks between them, for a footnote.
    var joinedParagraph: RtfParagraph {
        let paragraphs = paragraphs
        var joined: [RtfTextRun] = []
        for (index, paragraph) in paragraphs.enumerated() {
            if index > 0 {
                let last = joined.last
                joined.append(RtfTextRun(text: "\n", format: last?.format ?? .default, formatIndices: last?.formatIndices ?? .default))
            }
            joined += paragraph.runs
        }
        return RtfParagraph(
            runs: joined,
            format: paragraphs.first?.format ?? .default,
            embeddedContent: paragraphs.flatMap(\.embeddedContent)
        )
    }
}
