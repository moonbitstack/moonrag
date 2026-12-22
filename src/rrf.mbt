// Multi-list Reciprocal Rank Fusion (RRF) and ColBERT MaxSim late-interaction scoring.

///|
/// Fuse multiple ranked retrieval lists using Reciprocal Rank Fusion
/// `sum(1 / (k + rank_i))` (Cormack et al., `k = 60` default).
pub fn rrf_fuse(
  lists : ArrayView[Array[Scored]],
  limit~ : Int32 = 5,
  k~ : Double = 60.0,
) -> Array[Scored] {
  if limit <= 0 || lists.is_empty() {
    return []
  }
  let k_eff = if k <= 0.0 { 60.0 } else { k }
  let scores : Map[String, Double] = Map([])
  let docs : Map[String, Document] = Map([])
  let order : Array[String] = []
  for list in lists {
    for r = 0; r < list.length(); r = r + 1 {
      let hit = list[r]
      let id = hit.document.id.unwrap_or(hit.document.text)
      if !docs.contains(id) {
        docs[id] = hit.document
        order.push(id)
      }
      scores[id] = scores.get(id).unwrap_or(0.0) +
        1.0 / (k_eff + (r + 1).to_double())
    }
  }
  let fused : Array[Scored] = []
  for id in order {
    fused.push({ document: docs[id], score: scores[id], })
  }
  rank(fused, limit)
}

///|
/// ColBERT late-interaction `MaxSim` score:
/// `sum_i max_j (q_i . d_j)` over token-level embedding matrices.
pub fn colbert_max_sim(
  query_tokens : ArrayView[Array[Double]],
  doc_tokens : ArrayView[Array[Double]],
) -> Double raise {
  if query_tokens.is_empty() || doc_tokens.is_empty() {
    return 0.0
  }
  let mut total = 0.0
  for q in query_tokens {
    let mut best = dot_product(q, doc_tokens[0])
    for j = 1; j < doc_tokens.length(); j = j + 1 {
      let s = dot_product(q, doc_tokens[j])
      if s > best {
        best = s
      }
    }
    total = total + best
  }
  total
}
