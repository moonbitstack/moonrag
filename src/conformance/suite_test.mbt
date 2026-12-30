// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async test "conformance suite passes on Flat and Hnsw InMemoryVectorStore" {
  let embedder = @moonrag.HashingEmbedder::new(dimension=64)
  let flat = @moonrag.InMemoryVectorStore::with_index(
    embedder,
    kind=@moonrag.IndexKind::Flat,
  )
  @conformance.run_vector_store_suite(flat, embedder)
  let hnsw = @moonrag.InMemoryVectorStore::with_index(
    embedder,
    kind=@moonrag.IndexKind::Hnsw(m=16, ef_construction=64, ef_search=32),
  )
  @conformance.run_vector_store_suite(hnsw, embedder)
  let snap = hnsw.encode_index()
  assert_true(!snap.is_empty())
  @conformance.run_splitter_suite(
    @split.RecursiveSplitter::new(chunk_size=32, chunk_overlap=0),
  )
}
