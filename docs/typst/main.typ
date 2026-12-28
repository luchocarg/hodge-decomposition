#import "template.typ": spec-doc

#show: spec-doc.with(
  title: "Hodge-Decomposition & HodgeRank Engine",
  subtitle: "Combinatorial Hodge Theory, Preconditioned Conjugate Gradient Solvers, Layered Haskell Architecture, and WebAssembly Contract",
  version: "0.2.2.0",
  date: "2026",
)

#include "chapters/01_introduction.typ"
#include "chapters/02_mathematics.typ"
#include "chapters/03_hodgerank.typ"
#include "chapters/04_numerical_methods.typ"
#include "chapters/05_architecture.typ"
#include "chapters/06_api_and_wasm.typ"
#include "chapters/07_testing_and_limitations.typ"

#pagebreak()
#bibliography("references.bib", title: "References", style: "ieee")
