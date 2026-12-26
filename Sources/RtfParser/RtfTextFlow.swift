import ParserCore

/// One text of a document: the body, a header, a footer or a footnote. Collects paragraphs and tables.
struct RtfTextFlow: Sendable {
    let destination: RtfDestination.Kind
    /// The depth of the group that holds the text.
    let depth: Int

    /// The finished paragraphs and tables. The rows of a table that can still go on are not in here.
    private(set) var blocks: [RtfBlock] = []
    /// What has been read of a paragraph or a cell. Which of the two it is, only its end shows.
    private var runs: [RtfTextRun] = []
    private var content: [RtfEmbeddedContent] = []

    // Table state
    private var inTable = false
    /// Whether the table marks its paragraphs with \intbl. Not every program does.
    private var hasMarks = false
    /// 1 in a cell, 2 and more in a table inside of a cell.
    private var tableLevel = 1
    private var tableRows: [RtfTableRow] = []
    private var currentCells: [RtfTableCell] = []
    private var cellWidths: [Double] = []
    private var rowHeight: Double? = nil
    private var isLastRow = false

    init(destination: RtfDestination.Kind = .body, depth: Int = 0) {
        self.destination = destination
        self.depth = depth
    }

    // MARK: - Paragraphs

    mutating func append(_ text: String, format: RtfFormatState) {
        guard !text.isEmpty else { return }
        runs.append(RtfTextRun(text: text, format: format.charFormat, formatIndices: format.charFormatIndices))
    }

    mutating func endParagraph(format: RtfFormatState) {
        if inTable {
            // In table mode, \par creates a line break within the cell
            append("\n", format: format)
        } else {
            endTable()
            blocks.append(.paragraph(takeParagraph(format: format)))
        }
    }

    /// \pard: the paragraph is not in the table any more, unless an \intbl follows.
    mutating func resetParagraph() {
        if hasMarks { inTable = false }
        tableLevel = 1
    }

    mutating func endSection(format: RtfFormatState) {
        guard !inTable else { return }
        endTable()
        flushParagraph(format: format)
    }

    mutating func appendPageBreak(format: RtfFormatState) {
        endSection(format: format)
        blocks.append(.pageBreak)
    }

    mutating func append(_ embedded: RtfEmbeddedContent, format: RtfFormatState) {
        content.append(embedded)
        // Outside of a table, the paragraph ends behind it, for simplicity
        if !inTable { endParagraph(format: format) }
    }

    mutating func append(footnote: RtfParagraph) {
        if !inTable { endTable() }
        blocks.append(.footnote(footnote))
    }

    private mutating func flushParagraph(format: RtfFormatState) {
        guard hasParagraph else { return }
        blocks.append(.paragraph(takeParagraph(format: format)))
    }

    private var hasParagraph: Bool { !runs.isEmpty || !content.isEmpty }

    private mutating func takeParagraph(format: RtfFormatState) -> RtfParagraph {
        let paragraph = RtfParagraph(runs: runs, format: format.paraFormat, embeddedContent: content)
        runs = []
        content = []
        return paragraph
    }

    // MARK: - Tables

    /// \trowd: begins the definition of a row. It stands in front of the cells, behind them, or both.
    mutating func beginRow() {
        guard tableLevel < 2 else { return }
        inTable = true
        cellWidths = []
        rowHeight = nil
        isLastRow = false
    }

    /// \intbl: the paragraph is in a table.
    mutating func enterTable() {
        inTable = true
        hasMarks = true
    }

    mutating func setTableLevel(_ level: Int) {
        tableLevel = level
    }

    /// Adds the right border of a cell, in points from the left end of the row.
    mutating func addCellBorder(at position: Double) {
        guard tableLevel < 2 else { return }
        cellWidths.append(position)
    }

    mutating func setRowHeight(_ height: Double?) {
        guard tableLevel < 2 else { return }
        rowHeight = height
    }

    mutating func markLastRow() {
        guard tableLevel < 2 else { return }
        isLastRow = true
    }

    mutating func endCell(format: RtfFormatState) {
        currentCells.append(RtfTableCell(paragraphs: [takeParagraph(format: format)], width: width(ofCell: currentCells.count)))
    }

    mutating func endRow() {
        let cells = currentCells.enumerated().map { index, cell in
            RtfTableCell(paragraphs: cell.paragraphs, width: cell.width ?? width(ofCell: index), borders: cell.borders)
        }
        tableRows.append(RtfTableRow(cells: cells, height: rowHeight))
        currentCells = []
        cellWidths = []
        rowHeight = nil
        inTable = false
        if isLastRow { endTable() }
    }

    /// The width that the definition of the row gives a cell, if it has been read already.
    private func width(ofCell index: Int) -> Double? {
        guard index < cellWidths.count else { return nil }
        // cellx values are cumulative; compute individual width
        return cellWidths[index] - (index > 0 ? cellWidths[index - 1] : 0)
    }

    /// Ends the table, because something follows that is not a part of it.
    private mutating func endTable() {
        if !currentCells.isEmpty { endRow() }
        isLastRow = false
        hasMarks = false
        guard !tableRows.isEmpty else { return }
        blocks.append(.table(RtfTable(rows: tableRows)))
        tableRows = []
    }

    // MARK: - End

    /// Ends the cell, the table and the paragraph that are still open.
    mutating func finish(format: RtfFormatState) {
        let isInRow = inTable && !(currentCells.isEmpty && cellWidths.isEmpty)
        if isInRow, hasParagraph { endCell(format: format) }
        endTable()
        flushParagraph(format: format)
    }

    /// All paragraphs, for a header or footer. These have no tables, so a cell with text is a paragraph.
    var paragraphs: [RtfParagraph] {
        blocks.flatMap { block -> [RtfParagraph] in
            switch block {
            case .paragraph(let paragraph), .footnote(let paragraph):
                [paragraph]
            case .table(let table):
                table.rows.flatMap(\.cells).flatMap(\.paragraphs).filter { !$0.runs.isEmpty || !$0.embeddedContent.isEmpty }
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
