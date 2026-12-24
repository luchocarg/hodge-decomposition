// Shared technical-specification template for the Hodge-Decomposition Engine.
// Zero external Typst Universe dependencies (100% offline-compilable).

#let accent = rgb("#1d4ed8")
#let ink = rgb("#111827")
#let muted = rgb("#4b5563")
#let border-color = rgb("#d1d5db")
#let surface = rgb("#f8fafc")
#let warn-bg = rgb("#fffbeb")
#let warn-border = rgb("#d97706")
#let info-bg = rgb("#eff6ff")
#let info-border = rgb("#2563eb")
#let theorem-bg = rgb("#f5f3ff")
#let theorem-border = rgb("#6d28d9")

#let callout(title, bg, stroke-color, body) = block(
  width: 100%,
  breakable: false,
  fill: bg,
  stroke: (left: 3pt + stroke-color, rest: 0.5pt + border-color),
  radius: (right: 4pt),
  inset: (x: 12pt, y: 9pt),
  above: 10pt,
  below: 10pt,
)[
  #text(weight: "bold", fill: stroke-color, size: 9.5pt)[#title]
  #v(3pt)
  #body
]

#let definition(title, body) = callout("Definition — " + title, info-bg, info-border, body)
#let theorem(title, body) = callout("Theorem — " + title, theorem-bg, theorem-border, body)
#let remark(title, body) = callout("Remark — " + title, surface, muted, body)
#let warning(title, body) = callout("Warning — " + title, warn-bg, warn-border, body)

#let arch-box(title, subtitle, fill-color: surface, stroke-color: accent) = rect(
  width: 100%,
  fill: fill-color,
  stroke: 1pt + stroke-color,
  radius: 4pt,
  inset: (x: 8pt, y: 7pt),
)[
  #align(center)[
    #text(weight: "bold", size: 9pt, fill: ink)[#title] \
    #text(size: 8pt, fill: muted)[#subtitle]
  ]
]

#let spec-doc(
  title: "",
  subtitle: "",
  version: "",
  date: "",
  body,
) = {
  set document(title: title)

  set page(
    paper: "a4",
    margin: (top: 2.4cm, bottom: 2.4cm, left: 2.2cm, right: 2.2cm),
    header: align(right)[
      #text(size: 8.5pt, fill: muted)[#title — v#version]
    ],
    footer: align(center)[
      #text(size: 8.5pt, fill: muted)[#context [Page #counter(page).display("1 / 1", both: true)]]
    ],
  )

  set text(
    font: "Libertinus Serif",
    size: 10.5pt,
    fill: ink,
    lang: "en",
  )

  set par(justify: true, leading: 0.65em)

  set heading(numbering: "1.1")
  show heading.where(level: 1): it => {
    pagebreak(weak: true)
    v(6pt)
    text(size: 16pt, weight: "bold", fill: accent)[#it]
    v(4pt)
    line(length: 100%, stroke: 0.8pt + border-color)
    v(8pt)
  }
  show heading.where(level: 2): it => {
    v(10pt)
    text(size: 12.5pt, weight: "bold", fill: ink)[#it]
    v(4pt)
  }
  show heading.where(level: 3): it => {
    v(7pt)
    text(size: 10.8pt, weight: "bold", fill: muted)[#it]
    v(2pt)
  }

  set math.equation(numbering: "(1)")

  show raw.where(block: true): it => block(
    width: 100%,
    breakable: true,
    fill: surface,
    stroke: 0.6pt + border-color,
    radius: 4pt,
    inset: 9pt,
    text(size: 8pt, it),
  )

  show raw.where(block: false): it => box(
    fill: surface,
    inset: (x: 3pt, y: 1pt),
    outset: (y: 1pt),
    radius: 2pt,
    text(size: 9pt, it),
  )

  set table(
    stroke: 0.5pt + border-color,
    inset: (x: 7pt, y: 6pt),
    fill: (_, y) => if y == 0 { surface } else { none },
  )
  show table: set par(justify: false)
  show table: set text(size: 9pt)
  show table.cell.where(y: 0): strong

  // Title Block
  v(2.2cm)
  block(
    width: 100%,
    stroke: (left: 4pt + accent),
    inset: (left: 16pt, y: 8pt),
  )[
    #text(size: 10pt, weight: "bold", fill: accent, tracking: 0.08em)[TECHNICAL SPECIFICATION]
    #v(6pt)
    #text(size: 22pt, weight: "bold", fill: ink, hyphenate: false)[#title]
    #v(6pt)
    #text(size: 11.5pt, fill: muted, hyphenate: false)[#subtitle]
    #v(14pt)
    #text(size: 9.5pt, fill: muted)[
      Version *#version* #h(12pt) | #h(12pt) Target Architecture: Haskell (GHC 9.4) & WebAssembly (WASI Reactor) #h(12pt) | #h(12pt) #date
    ]
  ]

  v(1.2cm)
  outline(title: [Contents], indent: 1.5em, depth: 2)
  pagebreak()

  body
}
