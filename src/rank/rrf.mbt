// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Reciprocal Rank Fusion over `lists`: `sum_i 1 / (k + rank_i)` with `k = 60` default.
pub fn rrf(
  lists : ArrayView[Array[@moonrag.Scored]],
  limit~ : Int32 = 5,
  k~ : Double = 60.0,
) -> Array[@moonrag.Scored] {
  @moonrag.rrf_fuse(lists, limit~, k~)
}

///|
/// Min-max normalized convex weighted fusion across `lists`.
/// Raises `@moonrag.Mismatch` when `lists.length() != weights.length()`.
pub fn weighted_fuse(
  lists : ArrayView[Array[@moonrag.Scored]],
  weights : ArrayView[Double],
  limit~ : Int32 = 5,
) -> Array[@moonrag.Scored] raise {
  guard lists.length() == weights.length() else {
    raise @moonrag.Mismatch(got=weights.length(), want=lists.length())
  }
  if limit <= 0 || lists.is_empty() {
    return []
  }
  let scores : Map[String, Double] = Map([])
  let docs : Map[String, @moonrag.Document] = Map([])
  let order : Array[String] = []
  for idx = 0; idx < lists.length(); idx = idx + 1 {
    let list = lists[idx]
    if list.is_empty() {
      continue
    }
    let w = weights[idx]
    let mut lo = list[0].score
    let mut hi = list[0].score
    for h in list {
      if h.score < lo {
        lo = h.score
      }
      if h.score > hi {
        hi = h.score
      }
    }
    let span = hi - lo
    for h in list {
      let key = h.document.id.unwrap_or(h.document.text)
      if !docs.contains(key) {
        docs[key] = h.document
        order.push(key)
      }
      let norm = if span > 0.0 { (h.score - lo) / span } else { 1.0 }
      scores[key] = scores.get(key).unwrap_or(0.0) + w * norm
    }
  }
  let fused : Array[@moonrag.Scored] = []
  for key in order {
    fused.push({ document: docs[key], score: scores[key], })
  }
  @moonrag.rank(fused, limit)
}
