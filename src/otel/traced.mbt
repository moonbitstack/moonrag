// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// OpenTelemetry tracing and metrics decorators for `moonrag` retrievers and stores.
// Document text is redacted by default to avoid leaking sensitive corpus payloads.

///|
/// Wraps any `&@moonrag.Retriever` with OpenTelemetry span and counter emission.
pub struct TracedRetriever {
  inner : &@moonrag.Retriever
  tracer : @trace.Tracer
  requests : @meter.Counter?
  hits_count : @meter.Counter?
  name : String
  record_query : Bool
  clock : () -> Int64
}

///|
pub fn TracedRetriever::new(
  inner : &@moonrag.Retriever,
  tracer : @trace.Tracer,
  name~ : String = "moonrag.retrieve",
  requests? : @meter.Counter,
  hits_count? : @meter.Counter,
  record_query~ : Bool = false,
  clock~ : () -> Int64 = fn() { 0L },
) -> TracedRetriever {
  { inner, tracer, requests, hits_count, name, record_query, clock, }
}

///|
/// Convenience constructor wrapping a retriever with OTel tracing.
pub fn traced_retriever(
  inner : &@moonrag.Retriever,
  tracer : @trace.Tracer,
  name~ : String = "moonrag.retrieve",
  requests? : @meter.Counter,
  hits_count? : @meter.Counter,
  record_query~ : Bool = false,
  clock~ : () -> Int64 = fn() { 0L },
) -> TracedRetriever {
  TracedRetriever::new(
    inner,
    tracer,
    name~,
    requests?,
    hits_count?,
    record_query~,
    clock~,
  )
}

///|
pub impl @moonrag.Retriever for TracedRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let attrs : Array[(String, @trace.Value)] = [
    ("gen_ai.operation.name", @trace.Value::Str("retrieve")),
    ("moonrag.limit", @trace.Value::Int(limit.to_int64())),
  ]
  if self.record_query {
    attrs.push(("gen_ai.request.query", @trace.Value::Str(query)))
  }
  let span = self.tracer.start(self.name, at=(self.clock)(), attributes=attrs)
  let m_attrs = @meter.Attributes::new(entries=[
    ("gen_ai.operation.name", @trace.Value::Str("retrieve")),
    ("moonrag.component", @trace.Value::Str(self.name)),
  ])
  if self.requests is Some(counter) {
    counter.inc(attributes=m_attrs)
  }
  errdefer {
    span.set_status(@trace.Status::Error("retrieve failed"))
    span.finish(at=(self.clock)())
  }
  let hits = self.inner.retrieve(query, limit~)
  span.set_attribute(
    "moonrag.hit_count",
    @trace.Value::Int(hits.length().to_int64()),
  )
  if !hits.is_empty() {
    span.set_attribute("moonrag.top_score", @trace.Value::Double(hits[0].score))
  }
  if self.hits_count is Some(counter) {
    counter.add(hits.length().to_double(), attributes=m_attrs)
  }
  span.set_status(@trace.Status::Ok)
  span.finish(at=(self.clock)())
  hits
}

///|
pub extend TracedRetriever with @moonrag.Retriever::{retrieve}

///|
/// Wraps any `&@moonrag.VectorStore` with OpenTelemetry span and operation tracking.
pub struct TracedStore {
  inner : &@moonrag.VectorStore
  tracer : @trace.Tracer
  name : String
  clock : () -> Int64
}

///|
pub fn TracedStore::new(
  inner : &@moonrag.VectorStore,
  tracer : @trace.Tracer,
  name~ : String = "moonrag.store",
  clock~ : () -> Int64 = fn() { 0L },
) -> TracedStore {
  { inner, tracer, name, clock, }
}

///|
pub fn traced_store(
  inner : &@moonrag.VectorStore,
  tracer : @trace.Tracer,
  name~ : String = "moonrag.store",
  clock~ : () -> Int64 = fn() { 0L },
) -> TracedStore {
  TracedStore::new(inner, tracer, name~, clock~)
}

///|
pub impl @moonrag.VectorStore for TracedStore with fn add(self, documents) {
  let span = self.tracer.start(self.name + ".add", at=(self.clock)(), attributes=[
    ("gen_ai.operation.name", @trace.Value::Str("store.add")),
    ("moonrag.doc_count", @trace.Value::Int(documents.length().to_int64())),
  ])
  errdefer {
    span.set_status(@trace.Status::Error("add failed"))
    span.finish(at=(self.clock)())
  }
  let ids = self.inner.add(documents)
  span.set_status(@trace.Status::Ok)
  span.finish(at=(self.clock)())
  ids
}

///|
pub impl @moonrag.VectorStore for TracedStore with fn delete(self, ids) {
  let span = self.tracer.start(self.name + ".delete", at=(self.clock)(), attributes=[
    ("gen_ai.operation.name", @trace.Value::Str("store.delete")),
    ("moonrag.id_count", @trace.Value::Int(ids.length().to_int64())),
  ])
  errdefer {
    span.set_status(@trace.Status::Error("delete failed"))
    span.finish(at=(self.clock)())
  }
  self.inner.delete(ids)
  span.set_status(@trace.Status::Ok)
  span.finish(at=(self.clock)())
}

///|
pub impl @moonrag.VectorStore for TracedStore with fn search(
  self,
  vector,
  limit~,
  filter?,
) {
  let span = self.tracer.start(self.name + ".search", at=(self.clock)(), attributes=[
    ("gen_ai.operation.name", @trace.Value::Str("store.search")),
    ("moonrag.limit", @trace.Value::Int(limit.to_int64())),
    ("moonrag.filtered", @trace.Value::Bool(filter is Some(_))),
  ])
  errdefer {
    span.set_status(@trace.Status::Error("search failed"))
    span.finish(at=(self.clock)())
  }
  let hits = match filter {
    Some(f) => self.inner.search(vector, limit~, filter=f)
    None => self.inner.search(vector, limit~)
  }
  span.set_attribute(
    "moonrag.hit_count",
    @trace.Value::Int(hits.length().to_int64()),
  )
  span.set_status(@trace.Status::Ok)
  span.finish(at=(self.clock)())
  hits
}

///|
pub extend TracedStore with @moonrag.VectorStore::{add, delete, search}
