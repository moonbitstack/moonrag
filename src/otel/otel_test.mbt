// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async test "traced_retriever emits span and counts hits" {
  let recorder = @trace.Recorder::new()
  let tracer = @trace.Tracer::new(
    rand=fn(n) { Bytes::make(n, b'\x01') },
    sink=recorder,
    sampler=@trace.always,
  )
  let embedder = @moonrag.HashingEmbedder::new()
  let store = @moonrag.InMemoryVectorStore::new(embedder)
  ignore(
    store.add([
      @moonrag.Document::new("MoonBit WebAssembly vector search", id="a"),
    ]),
  )
  let base = @moonrag.SimilarityRetriever::new(embedder, store)
  let traced = @otel.traced_retriever(base, tracer, name="rag.test")
  let hits = @moonrag.Retriever::retrieve(traced, "MoonBit", limit=2)
  assert_eq(hits.length(), 1)
  assert_eq(recorder.len(), 1)
  let span = recorder.spans()[0]
  assert_eq(span.name, "rag.test")
  assert_eq(span.status, @trace.Status::Ok)
}
