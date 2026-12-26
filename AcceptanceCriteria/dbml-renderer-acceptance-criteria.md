# Acceptance Criteria — DbmlRenderer (Swift)

**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Builds on:** DbmlParser (reading), LayoutEngine (places), DiagramRenderer (drawing)

`DbmlRenderer` turns a DBML text into a finished picture. The words *box*, *line* and *group* stand for `PositionedNode`, `PositionedEdge` and a node with children.

The parser only reads the text. What partials, aliases and names mean is found here, in the way of the [DBML documentation](https://dbml.dbdiagram.io/docs/) and its tools.

---

## 1. API

| ID | Criteria |
|----|----------|
| DB-01 | `DbmlRenderer(style:).render(_:)` returns a `DbmlDrawing` for every text. `layout` is nil if there is nothing to draw: an empty text, or one without tables, enums, groups and notes |
| DB-02 | `diagnostics` holds all diagnostics of the parser, among them those about a partial that does not exist and about a name that is there twice. Behind them stand the warnings of the renderer, about tables that do not exist (`undefinedTable`) |
| DB-03 | `DbmlView(_ text:)` and `DbmlView(_ drawing:)` show the picture in its natural size. Without a layout the view takes no space |
| DB-04 | The same text and style always give the same drawing. Boxes do not lie on each other, no line runs through a box or through the title of a group, and no text lies on a box or on another text. Around the picture is a margin of 8 points |
| DB-05 | A text with mistakes gives a drawing of what could be read |

## 2. Tables

| ID | Criteria |
|----|----------|
| DB-10 | A table is a rectangle with its name in bold, and with its schema in front if the text gives one: `core.users`. A name is drawn as it is, with any characters: `a<br>b`. Only a name with a dot keeps its quotes, because it would look like a schema and a name. The box has the name as ID, as DBML writes it, but without `public`: `users`, `core.users`, `"order items"`. What stands in it is in `nodeTables` |
| DB-11 | Below the name stand the columns, one in each row, in the order of the text, with a line above them: name, type, marks and note. A type has its arguments: `decimal(10, 2)`. There is room for marks or notes only if the table has some |
| DB-12 | The marks are `pk`, `unique`, `not null` and `increment`, in this order, with commas between them. An index gives marks too: `pk` to each of its columns, and `unique` if it has only one column |
| DB-13 | The columns of a `TablePartial` stand where the text puts them in, with their marks and notes. If several columns have the same name, the one of the table counts, or else the one of the last partial. The indexes of a partial belong to the table. Without such a partial, the table is drawn without its columns, and a message says so |
| DB-14 | Of two tables with the same name only the first one is drawn, with its relationships, and a message says so. `users` and `public.users` are the same name. The same holds for partials, and for enums |

## 3. Relationships

| ID | Criteria |
|----|----------|
| DB-20 | A relationship is a line between two tables, whichever of its three forms the text uses. Its ID is its place in `DbmlSchema.relationships`, from `0` on. Each end shows how many rows there are of the table that it is at: two bars for exactly one, the foot of a crow and a bar for one or more. A `?` at its side, as in `>?` and `?>`, says that there can be none: then a circle stands in the place of a bar. `<` goes from one to many, `>` from many to one, `-` from one to one, and `<>` from many to many |
| DB-21 | The picture goes from top to bottom, and the table with the key stands above the one with the foreign key, whichever of them the text names first. In `-`, the foreign key is the column with the `ref`, or else the one behind the sign. `<>` goes from the first table to the second one |
| DB-22 | The columns stand beside the line, each at its own table: `id`, or `(id, country)` for a key of several columns. In such a list, a name with a comma has quotes. The name of the relationship is the text in the middle |
| DB-23 | A name without a schema means the table with this alias, or else the one in `public`. Only a `ref` inside of a column always belongs to the table around it |
| DB-24 | A line from a table to itself comes back at the same side of its box |
| DB-25 | A column from a partial brings its relationship along, to each table with this partial. The IDs of these lines come after all others |
| DB-26 | A relationship that the text has twice is one line: with the same columns and the same ends, also the other way round, and with the same name or only one name. Other relationships between the same tables have a line each |
| DB-27 | A relationship with a table that does not exist is not drawn, and a message with the code `undefinedTable` says so. A place in the text gets one message, also if several tables have it from a partial |

## 4. Other Parts

| ID | Criteria |
|----|----------|
| DB-30 | An enum is a box like that of a table, with the word `enum` above its name, and a row for each value with its note. The ID has the word in front: `Enum job_status` |
| DB-31 | A `TableGroup` is a group with its name as title, and with the ID `TableGroup sales`. A table that several groups name is in the first one. Groups with the same name are one. A group without tables is a box that looks like a group. A name without a table gives a message |
| DB-32 | A note that stands alone is a box in the colours of a group |
| DB-33 | The name of the project is the title. It stands above the picture, in its middle |
| DB-34 | `nodeStyles` and `edgeStyles` of the app are kept. They count more than what the text says |
| DB-35 | What has no line to something else stands below everything that has one: first groups, then tables, then enums and notes, each of the three in about as many rows as columns. Tables without a line do the same inside of their group |
| DB-36 | The lines of a note are broken between two words, so that none is wider than 20 times the size of the font |

## 5. What Is Left Out

The picture does not show this:

- **Colours** of the text: `headercolor`, and `color` of groups and relationships. An app can style single boxes and lines by their IDs. The colours of `DiagramStyle.dbml` are for a light background.
- **Details of columns and tables:** default values, checks, records, aliases, and indexes, except for the marks of DB-12.
- **Details of relationships:** `delete` and `update`.
- **Notes** of tables, groups, indexes and the project, and the other settings of the project. The marks of Markdown in a note stand there as they are: `**two**`.
- **Which columns have an enum as type.** The type has the name of the enum, but there is no line.
- **Columns that do not exist.** If a relationship names one, it stands at the line as the text has it.
- **The row of a column.** A line begins at the box, so the text at its end says which column it means.
