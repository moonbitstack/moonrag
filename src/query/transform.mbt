// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Minimal LLM text generation contract for query rewriting (`MultiQuery`,
/// `HyDE`, `StepBack`) without coupling to any concrete model SDK.
pub(open) trait TextGen {
  async fn generate(Self, prompt : String) -> String
}

///|
/// Closure-backed adapter implementing `TextGen`.
struct FnTextGen {
  func : (String) -> String
}

///|
/// Wrap a synchronous generator closure as a `TextGen`.
pub fn FnTextGen::new(func : (String) -> String) -> FnTextGen {
  { func, }
}

///|
pub impl TextGen for FnTextGen with fn generate(self, prompt) {
  (self.func)(prompt)
}

///|
pub extend FnTextGen with TextGen::{generate}

///|
/// Expands a query into multiple reformulations via `&TextGen`, retrieves each
/// against `inner`, and merges results with Reciprocal Rank Fusion.
struct MultiQueryRetriever {
  inner : &@moonrag.Retriever
  gen : &TextGen
  rrf_k : Double
}

///|
pub fn MultiQueryRetriever::new(
  inner : &@moonrag.Retriever,
  gen : &TextGen,
  rrf_k~ : Double = 60.0,
) -> MultiQueryRetriever {
  { inner, gen, rrf_k, }
}

///|
pub impl @moonrag.Retriever for MultiQueryRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let raw = self.gen.generate(query)
  let queries : Array[String] = [query]
  for line_v in raw.split("\n") {
    let q = line_v.trim().to_owned()
    if q != "" && !queries.contains(q) {
      queries.push(q)
    }
  }
  let lists : Array[Array[@moonrag.Scored]] = []
  for q in queries {
    lists.push(self.inner.retrieve(q, limit~))
  }
  @moonrag.rrf_fuse(lists[:], limit~, k=self.rrf_k)
}

///|
pub extend MultiQueryRetriever with @moonrag.Retriever::{retrieve}

///|
/// Hypothetical Document Embeddings (`HyDE`): generates a hypothetical answer
/// passage via `&TextGen` and queries `inner` with that passage.
struct HydeRetriever {
  inner : &@moonrag.Retriever
  gen : &TextGen
}

///|
pub fn HydeRetriever::new(
  inner : &@moonrag.Retriever,
  gen : &TextGen,
) -> HydeRetriever {
  { inner, gen, }
}

///|
pub impl @moonrag.Retriever for HydeRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let passage = self.gen.generate(query).trim().to_owned()
  let q = if passage == "" { query } else { passage }
  self.inner.retrieve(q, limit~)
}

///|
pub extend HydeRetriever with @moonrag.Retriever::{retrieve}

///|
/// Step-Back retrieval: pairs the original specific query with a generated
/// higher-level conceptual query and fuses both lanes with RRF.
struct StepBackRetriever {
  inner : &@moonrag.Retriever
  gen : &TextGen
  rrf_k : Double
}

///|
pub fn StepBackRetriever::new(
  inner : &@moonrag.Retriever,
  gen : &TextGen,
  rrf_k~ : Double = 60.0,
) -> StepBackRetriever {
  { inner, gen, rrf_k, }
}

///|
pub impl @moonrag.Retriever for StepBackRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let abstract_q = self.gen.generate(query).trim().to_owned()
  let orig_hits = self.inner.retrieve(query, limit~)
  if abstract_q == "" || abstract_q == query {
    return orig_hits
  }
  let back_hits = self.inner.retrieve(abstract_q, limit~)
  @moonrag.rrf_fuse([orig_hits, back_hits][:], limit~, k=self.rrf_k)
}

///|
pub extend StepBackRetriever with @moonrag.Retriever::{retrieve}
