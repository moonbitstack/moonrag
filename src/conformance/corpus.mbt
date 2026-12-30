// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Shared deterministic corpus for cross-backend conformance suites.

///|
/// Build a small multilingual corpus with rich metadata for filter tests.
pub fn standard_corpus() -> Array[@moonrag.Document] {
  [
    @moonrag.Document::new(
      "MoonBit compiles to WebAssembly, JavaScript, and native binaries.",
      id="c1",
      meta=Map([
        ("lang", @json.Json::string("en")),
        ("year", @json.Json::number(2025.0)),
        (
          "tags",
          @json.Json::array([
            @json.Json::string("wasm"),
            @json.Json::string("compiler"),
          ]),
        ),
      ]),
    ),
    @moonrag.Document::new(
      "HNSW provides fast approximate nearest neighbor search over dense vectors.",
      id="c2",
      meta=Map([
        ("lang", @json.Json::string("en")),
        ("year", @json.Json::number(2024.0)),
        (
          "tags",
          @json.Json::array([
            @json.Json::string("vector"),
            @json.Json::string("ann"),
          ]),
        ),
      ]),
    ),
    @moonrag.Document::new(
      "Leiden community detection finds connected hierarchical clusters in graphs.",
      id="c3",
      meta=Map([
        ("lang", @json.Json::string("en")),
        ("year", @json.Json::number(2026.0)),
        (
          "tags",
          @json.Json::array([
            @json.Json::string("graph"),
            @json.Json::string("rag"),
          ]),
        ),
      ]),
    ),
  ]
}
