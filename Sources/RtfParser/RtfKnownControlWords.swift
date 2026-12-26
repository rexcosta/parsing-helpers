/// Comprehensive set of all control words defined in the RTF 1.9.1 specification.
/// Used to emit `unknownControlWord` diagnostics for unrecognized words.
struct RtfKnownControlWords: Sendable {
    static let all: Set<String> = [
        // Document formatting
        "rtf", "ansi", "ansicpg", "mac", "pc", "pca", "fbidis", "deff", "adeff",
        "deflang", "deflangfe", "adeflang",

        // Font table
        "fonttbl", "f", "fnil", "froman", "fswiss", "fmodern", "fscript", "fdecor",
        "ftech", "fbidi", "fcharset", "fprq", "falt", "fname", "panose", "flomajor",
        "fhimajor", "fdbmajor", "fbimajor", "flominor", "fhiminor", "fdbminor",
        "fbiminor",

        // Color table
        "colortbl", "red", "green", "blue", "ctint", "cshade",

        // Stylesheet
        "stylesheet", "s", "cs", "ds", "ts", "tsrowd", "sbasedon", "snext",
        "sautoupd", "shidden", "slink", "slocked", "spriority", "sqformat",
        "styrsid",

        // Character formatting
        "b", "i", "ul", "uld", "uldash", "uldashd", "uldashdd", "uldb", "ulhwave",
        "ulldash", "ulnone", "ulth", "ulthd", "ulthdash", "ulthdashd", "ulthdashdd",
        "ulthldash", "ulw", "ulwave",
        "strike", "striked1", "striked", "outl", "shad", "scaps", "caps",
        "v", "plain", "fs", "cf", "cb", "highlight",
        "super", "sub", "nosupersub", "up", "dn",
        "embo", "impr", "charscalex",
        "expnd", "expndtw", "kerning",
        "lang", "langfe", "langnp", "langfenp",
        "noproof", "ltrch", "rtlch",
        "accnone", "accdot", "acccomma",
        "dbch", "loch", "hich", "af",

        // Paragraph formatting
        "par", "pard", "ql", "qr", "qc", "qj", "qd",
        "fi", "li", "ri", "lin", "rin",
        "sb", "sa", "sl", "slmult",
        "keep", "keepn", "pagebb", "noline", "nowidctlpar", "widctlpar",
        "brdrb", "brdrl", "brdrr", "brdrt", "brdrbar", "brdrbtw",
        "brdrs", "brdrth", "brdrsh", "brdrdb", "brdrdot", "brdrdash",
        "brdrdashd", "brdrdashdd", "brdrtriple", "brdrtnthsg", "brdrhair",
        "brdrw", "brdrcf", "brsp",
        "itap", "listtext", "pntext",
        "ltrpar", "rtlpar",
        "hyphpar", "intbl",
        "level", "leveltext", "levelnumbers",
        "ls", "ilvl", "outlinelevel",
        "tab", "tx", "tqr", "tqc", "tqdec", "tb",
        "tldot", "tlhyph", "tlul", "tlth", "tleq",
        "adjustright",

        // Line and page breaks
        "line", "page", "column", "sect", "sectd",
        "sbknone", "sbkcol", "sbkpage", "sbkeven", "sbkodd",

        // Table
        "trowd", "row", "cell", "nestcell", "nestrow",
        "cellx", "trgaph", "trleft", "trrh", "trpaddb", "trpaddl", "trpaddr",
        "trpaddt", "trpaddfb", "trpaddfl", "trpaddfr", "trpaddft",
        "trbrdrb", "trbrdrl", "trbrdrr", "trbrdrt", "trbrdrh", "trbrdrv",
        "clbrdrb", "clbrdrl", "clbrdrr", "clbrdrt",
        "clvertalb", "clvertalc", "clvertalt",
        "clcbpat", "clcfpat", "clshdng",
        "clftsWidth", "clwWidth",
        "trftsWidth", "trwWidth", "trftsWidthB", "trwWidthB",
        "trftsWidthA", "trwWidthA",
        "trcbpat", "trcfpat", "trshdng",
        "lastrow", "irow", "irowband", "trqc", "trql", "trqr",
        "trautofit", "trhdr",
        "clmgf", "clmrg", "clvmgf", "clvmrg",
        "nesttableprops", "nonesttables",

        // Headers, footers, footnotes, annotations
        "header", "headerf", "headerl", "headerr",
        "footer", "footerf", "footerl", "footerr",
        "footnote", "ftnalt",
        "annotation", "atnid", "atnauthor", "atndate", "atnref",
        "atrfstart", "atrfend",

        // Fields
        "field", "fldrslt", "fldinst", "fldpriv", "flddirty", "fldedit",
        "fldlock", "fldtype",

        // Bookmarks, hyperlinks
        "bkmkstart", "bkmkend",

        // Embedded content
        "pict", "pngblip", "jpegblip", "wmetafile", "emfblip", "dibitmap",
        "macpict", "pmmetafile",
        "picw", "pich", "picwgoal", "pichgoal", "piccropl", "piccropr",
        "piccropt", "piccropb", "picscalex", "picscaley",
        "blipupi", "blipuid", "bliptag",
        "object", "objemb", "objlink", "objautlink", "objsub", "objpub",
        "objicemb", "objhtml", "objocx",
        "objw", "objh", "objscalex", "objscaley",
        "objdata", "objalias", "objclass", "objname", "objtime",
        "result", "rsltpict", "rsltrtf", "rslttxt",

        // Info / metadata
        "info", "title", "subject", "author", "manager", "company",
        "operator", "category", "keywords", "comment", "doccomm",
        "hlinkbase", "creatim", "revtim", "printim", "buptim",
        "yr", "mo", "dy", "hr", "min", "sec",
        "version", "vern", "edmins", "nofpages", "nofwords", "nofchars",
        "nofcharsws", "id",

        // Unicode
        "u", "uc", "upr", "ud",

        // Special characters
        "bullet", "endash", "emdash", "lquote", "rquote", "ldblquote",
        "rdblquote", "enspace", "emspace", "qmspace", "zwj", "zwnj", "zwbo", "zwnbo",
        "ltrmark", "rtlmark",

        // Binary data
        "bin",

        // Document properties
        "paperw", "paperh", "margl", "margr", "margt", "margb",
        "landscape", "gutter", "gutteralt", "margmirror",
        "facingp", "titlepg", "endnotes", "ftnnalc", "ftnnar", "ftnnrlc",
        "ftnnruc", "ftnbj", "ftntj", "ftnstart", "ftnrestart", "ftnrstcont",
        "aftnnar", "aftnnalc", "aftnnrlc", "aftnnruc",

        // Numbering / lists
        "pn", "pnlvl", "pnlvlblt", "pnlvlbody", "pnlvlcont",
        "pnf", "pnfs", "pnindent", "pnsp", "pnstart",
        "pndec", "pnucltr", "pnucrm", "pnlcltr", "pnlcrm",
        "pntxta", "pntxtb",
        "list", "listlevel", "listname", "listid", "listtemplateid",
        "listtable", "listoverridetable", "listoverride", "listoverridecount",
        "levelnfc", "levelstartat", "leveljc", "levelfollow",
        "levelold", "levelprev", "levelprevspace", "levelindent",
        "levelspace",

        // Revision tracking
        "revtbl", "revbar", "revised", "revauth", "revdttm",
        "deleted", "revauthdel", "revdttmdel",

        // Drawing / shapes
        "shp", "shpinst", "shprslt", "shptxt",
        "sp", "sn", "sv",
        "shpleft", "shptop", "shpright", "shpbottom",
        "shpz", "shpfhdr", "shpbxcolumn", "shpbxmargin", "shpbxpage",
        "shpbymargin", "shpbypage", "shpbypara",
        "shpwr", "shpwrk", "shpfblwtxt",
        "dpgroup", "dpendgroup",
        "do", "dobxcolumn", "dobxmargin", "dobxpage",
        "dobymargin", "dobypage", "dobypara",

        // Generator
        "generator",

        // Misc
        "viewkind", "viewscale",
        "pnseclvl",
        "xmlnstbl", "xmlopen", "xmlattr", "xmlattrns", "xmlattrname",
        "xmlattrvalue",
        "latentstyles", "lsdlockeddef", "lsdlockedexcept",
        "noqfpromote", "protlevel",
        "mmathPr", "wrapDefault",
        "aenddoc", "aendnotes", "aftnstart",
    ]
}
