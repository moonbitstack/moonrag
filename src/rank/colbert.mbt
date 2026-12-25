// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// ColBERT multi-vector late-interaction scorer computing `sum_i max_j (q_i . d_j)`
/// directly over `@moonvec/dist.dot`.
struct ColbertScorer {
  doc_tokens : Map[String, Array[Array[Double]]]
}

///|
/// Create an empty `ColbertScorer`.
pub fn ColbertScorer::new() -> ColbertScorer {
  { doc_tokens: Map([]), }
}

///|
/// Register token-level embedding matrix for `doc_id`.
pub fn ColbertScorer::register(
  self : ColbertScorer,
  doc_id : String,
  tokens : Array[Array[Double]],
) -> Unit {
  self.doc_tokens[doc_id] = tokens
}

///|
/// Compute ColBERT `MaxSim` between query token vectors and document token vectors.
pub fn max_sim(
  query_tokens : ArrayView[Array[Double]],
  doc_tokens : ArrayView[Array[Double]],
) -> Double raise {
  if query_tokens.is_empty() || doc_tokens.is_empty() {
    return 0.0
  }
  let mut total = 0.0
  for q in query_tokens {
    guard q.length() == doc_tokens[0].length() else {
      raise @moonrag.Mismatch(got=doc_tokens[0].length(), want=q.length())
    }
    let mut best = @dist.dot(q[:], doc_tokens[0][:])
    for j = 1; j < doc_tokens.length(); j = j + 1 {
      guard q.length() == doc_tokens[j].length() else {
        raise @moonrag.Mismatch(got=doc_tokens[j].length(), want=q.length())
      }
      let s = @dist.dot(q[:], doc_tokens[j][:])
      if s > best {
        best = s
      }
    }
    total = total + best
  }
  total
}

///|
/// Rerank candidate `hits` by registered ColBERT token matrices against `query_tokens`.
pub fn ColbertScorer::rerank_docs(
  self : ColbertScorer,
  query_tokens : ArrayView[Array[Double]],
  hits : ArrayView[@moonrag.Scored],
  limit~ : Int32 = 5,
) -> Array[@moonrag.Scored] raise {
  let rescored : Array[@moonrag.Scored] = []
  for h in hits {
    let key = h.document.id.unwrap_or(h.document.text)
    let s = match self.doc_tokens.get(key) {
      Some(dtoks) => max_sim(query_tokens, dtoks[:])
      None => h.score
    }
    rescored.push({ document: h.document, score: s, })
  }
  @moonrag.rank(rescored, limit)
}
