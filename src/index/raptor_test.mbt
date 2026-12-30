// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct JoinSummarizer {}

///|
impl @index.RaptorSummarizer for JoinSummarizer with fn summarize(_self, texts) {
  "SUMMARY: " + texts.to_owned().join(" | ")
}

///|
async test "RaptorIndex builds hierarchy and searches both modes" {
  let embedder = @moonrag.HashingEmbedder::new(dimension=64)
  let raptor = @index.RaptorIndex::new(
    embedder,
    JoinSummarizer::{ },
    cluster_size=2,
    max_levels=3,
  )
  let docs = [
    @moonrag.Document::new("MoonBit wasm compiler runtime", id="d0"),
    @moonrag.Document::new("WebAssembly binary target optimization", id="d1"),
    @moonrag.Document::new("PostgreSQL pgvector HNSW index", id="d2"),
    @moonrag.Document::new("Vector database hybrid search RRF", id="d3"),
  ]
  raptor.build(docs)
  assert_true(raptor.height() >= 2)
  assert_true(raptor.node_count() > docs.length())
  let ret_collapsed = @index.RaptorRetriever::new(
    raptor,
    mode=@index.RaptorMode::CollapsedTree,
  )
  let hits1 = @moonrag.Retriever::retrieve(
    ret_collapsed,
    "pgvector HNSW",
    limit=2,
  )
  assert_eq(hits1.length(), 2)
  let ret_tree = @index.RaptorRetriever::new(
    raptor,
    mode=@index.RaptorMode::TreeTraversal(beam_width=1),
  )
  let hits2 = @moonrag.Retriever::retrieve(ret_tree, "MoonBit wasm", limit=2)
  assert_eq(hits2.length(), 2)
}

///|
async test "ParentChildRetriever merges siblings above threshold" {
  let embedder = @moonrag.HashingEmbedder::new(dimension=64)
  let store = @moonrag.InMemoryVectorStore::new(embedder)
  let parent = @moonrag.Document::new("Complete guide to HNSW.", id="p1")
  let c1 = @moonrag.Document::new("HNSW layers guide", id="p1#0")
  let c2 = @moonrag.Document::new("HNSW search guide", id="p1#1")
  ignore(store.add([c1, c2]))
  let pci = @moonrag.ParentChildIndex::new()
  pci.register(parent, ["p1#0", "p1#1"][:])
  let base = @moonrag.SimilarityRetriever::new(embedder, store)
  let pcr = @index.ParentChildRetriever::new(base, pci, merge_threshold=2)
  let hits = @moonrag.Retriever::retrieve(pcr, "HNSW guide", limit=3)
  assert_eq(hits.length(), 1)
  assert_eq(hits[0].document.id, Some("p1"))
}
