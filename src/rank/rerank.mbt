// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open reranking contract (cross-encoder, LLM listwise, or late interaction).
pub(open) trait Reranker {
  async fn rerank(
    Self,
    query : String,
    hits : ArrayView[@moonrag.Scored],
    limit~ : Int32,
  ) -> Array[@moonrag.Scored]
}

///|
/// Closure-backed adapter implementing `Reranker`.
struct FnReranker {
  func : (String, ArrayView[@moonrag.Scored], Int32) -> Array[@moonrag.Scored]
}

///|
/// Wrap a synchronous scoring function as a `Reranker`.
pub fn FnReranker::new(
  func : (String, ArrayView[@moonrag.Scored], Int32) -> Array[@moonrag.Scored],
) -> FnReranker {
  { func, }
}

///|
pub impl Reranker for FnReranker with fn rerank(self, query, hits, limit~) {
  (self.func)(query, hits, limit)
}

///|
pub extend FnReranker with Reranker::{rerank}

///|
/// Multi-lane hybrid retriever fusing any number of `&@moonrag.Retriever`
/// branches via RRF (or convex `weights`) followed by an optional `&Reranker`.
struct HybridRetriever {
  lanes : Array[&@moonrag.Retriever]
  weights : Array[Double]?
  rrf_k : Double
  fetch_limit : Int32
  reranker : &Reranker?
}

///|
/// Construct a `HybridRetriever` across `lanes`.
pub fn HybridRetriever::new(
  lanes : Array[&@moonrag.Retriever],
  weights? : Array[Double],
  rrf_k~ : Double = 60.0,
  fetch_limit~ : Int32 = 20,
  reranker? : &Reranker,
) -> HybridRetriever {
  { lanes, weights, rrf_k, fetch_limit, reranker, }
}

///|
pub impl @moonrag.Retriever for HybridRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  if limit <= 0 || self.lanes.is_empty() {
    return []
  }
  let per_lane = if self.fetch_limit > limit { self.fetch_limit } else { limit }
  let lists : Array[Array[@moonrag.Scored]] = []
  for lane in self.lanes {
    lists.push(lane.retrieve(query, limit=per_lane))
  }
  let fused = match self.weights {
    Some(w) => weighted_fuse(lists[:], w[:], limit=per_lane)
    None => rrf(lists[:], limit=per_lane, k=self.rrf_k)
  }
  match self.reranker {
    Some(r) => r.rerank(query, fused[:], limit~)
    None => @moonrag.rank(fused, limit)
  }
}

///|
pub extend HybridRetriever with @moonrag.Retriever::{retrieve}
