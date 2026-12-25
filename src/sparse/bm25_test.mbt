// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "SparseIndex supports BM25, BM25+, incremental remove, and Filter" {
  let bm25 = @sparse.SparseIndex::new()
  let bm25p = @sparse.SparseIndex::new(delta=1.0)
  let d1 = @moonrag.Document::new("moonbit error E4015 compiler check", id="d1").set_meta(
    "lang",
    Json::string("mbt"),
  )
  let d2 = @moonrag.Document::new(
    "python compiler guide padding padding padding padding padding padding error",
    id="d2",
  ).set_meta("lang", Json::string("py"))
  bm25.add(d1)
  bm25.add(d2)
  bm25p.add(d1)
  bm25p.add(d2)

  let h_base = bm25.search("error E4015", limit=5)
  assert_eq(h_base.length(), 2)
  assert_eq(h_base[0].document.id, Some("d1"))

  let h_plus = bm25p.search("error E4015", limit=5)
  assert_true(h_plus[1].score > h_base[1].score)

  let filtered = bm25.search(
    "error",
    limit=5,
    filter=@moonrag.Filter::Equal("lang", Json::string("py")),
  )
  assert_eq(filtered.length(), 1)
  assert_eq(filtered[0].document.id, Some("d2"))

  assert_true(bm25.remove("d1"))
  assert_false(bm25.remove("missing"))
  assert_eq(bm25.length(), 1)
  let after = bm25.search("E4015", limit=5)
  assert_eq(after.length(), 0)
}

///|
async test "SparseIndex implements moonrag Retriever" {
  let idx = @sparse.SparseIndex::new()
  idx.add(@moonrag.Document::new("rust webgpu metal backend", id="gpu"))
  idx.add(@moonrag.Document::new("sqlite btree index", id="db"))
  let r : &@moonrag.Retriever = idx
  let hits = r.retrieve("metal webgpu", limit=1)
  assert_eq(hits.length(), 1)
  assert_eq(hits[0].document.id, Some("gpu"))
}
