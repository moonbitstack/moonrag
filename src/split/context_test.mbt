// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct StaticContextGen {}

///|
impl @split.ContextGen for StaticContextGen with fn generate(_self, _prompt) {
  "Section: Retrieval Architecture"
}

///|
struct StaticPropGen {}

///|
impl @split.ContextGen for StaticPropGen with fn generate(_self, _prompt) {
  "- HNSW uses navigable small-world graphs.\n- BM25 scores lexical term frequency."
}

///|
async test "ContextualSplitter prepends context header" {
  let base = @split.RecursiveSplitter::new(chunk_size=100, chunk_overlap=0)
  let cs = @split.ContextualSplitter::new(base, StaticContextGen::{ })
  let chunks = cs.split_async(
    @moonrag.Document::new("Fast vector search.", id="d1"),
  )
  assert_eq(chunks.length(), 1)
  assert_true(chunks[0].text.contains("Section: Retrieval Architecture"))
  assert_eq(
    chunks[0].str_meta("context_header"),
    Some("Section: Retrieval Architecture"),
  )
}

///|
async test "PropositionSplitter emits atomic propositions" {
  let ps = @split.PropositionSplitter::new(StaticPropGen::{ })
  let chunks = ps.split_async(@moonrag.Document::new("HNSW and BM25.", id="d2"))
  assert_eq(chunks.length(), 2)
  assert_eq(chunks[0].text, "HNSW uses navigable small-world graphs.")
  assert_eq(chunks[1].text, "BM25 scores lexical term frequency.")
}
