// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Maximal Marginal Relevance reranking delegated to `@moonvec/dist.cos`.
pub fn mmr_rerank(
  query : ArrayView[Double],
  candidates : ArrayView[@moonrag.Candidate],
  limit~ : Int32,
  lambda~ : Double = 0.5,
) -> Array[@moonrag.Scored] raise {
  if limit <= 0 || candidates.is_empty() {
    return []
  }
  let remaining : Array[Int32] = []
  let relevance : Array[Double] = []
  for i, c in candidates {
    guard c.vector.length() == query.length() else {
      raise @moonrag.Refused::Mismatch(
        got=c.vector.length(),
        want=query.length(),
      )
    }
    remaining.push(i)
    relevance.push(1.0 - @dist.cos(query, c.vector[:]))
  }
  let picked : Array[Int32] = []
  while picked.length() < limit && remaining.length() > 0 {
    let mut best_pos = 0
    let mut best_score = 0.0
    for pos, idx in remaining {
      let score = if picked.length() == 0 || lambda >= 1.0 {
        relevance[idx]
      } else {
        let mut overlap = -2.0
        for chosen in picked {
          let sim = 1.0 -
            @dist.cos(candidates[idx].vector[:], candidates[chosen].vector[:])
          if sim > overlap {
            overlap = sim
          }
        }
        lambda * relevance[idx] - (1.0 - lambda) * overlap
      }
      if pos == 0 || score > best_score {
        best_pos = pos
        best_score = score
      }
    }
    let chosen = remaining.remove(best_pos)
    picked.push(chosen)
  }
  let out : Array[@moonrag.Scored] = []
  for idx in picked {
    out.push({ document: candidates[idx].document, score: relevance[idx], })
  }
  out
}
