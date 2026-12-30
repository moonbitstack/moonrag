// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// ColBERTv2 late-interaction MaxSim scorer backed by `@moonvec.NDArray` with
// optional Int8 quantization for reduced memory footprint.

///|
/// Quantized token matrix for compact ColBERT storage (`Int8` symmetric scale).
#derive(Debug)
pub(all) struct ColbertMatrix {
  rows : Int32
  cols : Int32
  scale : Double
  data : Array[Int32]
}

///|
/// Encode a dense token matrix (`rows x cols`) into a symmetric `Int8`-scaled `ColbertMatrix`.
pub fn ColbertMatrix::quantize(
  tokens : ArrayView[Array[Double]],
) -> ColbertMatrix raise {
  if tokens.is_empty() {
    return { rows: 0, cols: 0, scale: 1.0, data: [], }
  }
  let cols = tokens[0].length()
  let mut max_abs = 0.0
  for row in tokens {
    guard row.length() == cols else {
      raise @moonrag.Refused::Mismatch(got=row.length(), want=cols)
    }
    for v in row {
      let a = v.abs()
      if a > max_abs {
        max_abs = a
      }
    }
  }
  let scale = if max_abs == 0.0 { 1.0 } else { max_abs / 127.0 }
  let data : Array[Int32] = []
  for row in tokens {
    for v in row {
      let q = (v / scale).round().to_int()
      let clamped = if q > 127 { 127 } else if q < -127 { -127 } else { q }
      data.push(clamped)
    }
  }
  { rows: tokens.length(), cols, scale, data, }
}

///|
/// Dequantize into a `@moonvec.NDArray` of shape `[rows, cols]`.
pub fn ColbertMatrix::to_ndarray(
  self : ColbertMatrix,
) -> @moonvec.NDArray raise @moonvec.Refused {
  let flat = self.data.map(fn(q) { q.to_double() * self.scale })
  @moonvec.from_doubles(flat, [self.rows, self.cols])
}

///|
/// ColBERT MaxSim between a dense query token matrix and a quantized `ColbertMatrix`.
pub fn max_sim_quantized(
  query_tokens : ArrayView[Array[Double]],
  doc_matrix : ColbertMatrix,
) -> Double raise {
  if query_tokens.is_empty() || doc_matrix.rows == 0 {
    return 0.0
  }
  let mut total = 0.0
  for q in query_tokens {
    guard q.length() == doc_matrix.cols else {
      raise @moonrag.Refused::Mismatch(got=doc_matrix.cols, want=q.length())
    }
    let mut best = 0.0
    for r = 0; r < doc_matrix.rows; r = r + 1 {
      let base = r * doc_matrix.cols
      let mut dot = 0.0
      for c = 0; c < doc_matrix.cols; c = c + 1 {
        dot = dot + q[c] * doc_matrix.data[base + c].to_double()
      }
      let scaled = dot * doc_matrix.scale
      if r == 0 || scaled > best {
        best = scaled
      }
    }
    total = total + best
  }
  total
}

///|
/// ColBERT multi-vector late-interaction scorer computing `sum_i max_j (q_i . d_j)`
/// directly over `@moonvec/dist.dot` and optional `@moonvec.NDArray` quantized storage.
struct ColbertScorer {
  doc_tokens : Map[String, Array[Array[Double]]]
  quantized : Map[String, ColbertMatrix]
}

///|
/// Create an empty `ColbertScorer`.
pub fn ColbertScorer::new() -> ColbertScorer {
  { doc_tokens: Map([]), quantized: Map([]), }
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
/// Register a compact `Int8`-quantized token matrix for `doc_id`.
pub fn ColbertScorer::register_quantized(
  self : ColbertScorer,
  doc_id : String,
  tokens : ArrayView[Array[Double]],
) -> Unit raise {
  self.quantized[doc_id] = ColbertMatrix::quantize(tokens)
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
      raise @moonrag.Refused::Mismatch(
        got=doc_tokens[0].length(),
        want=q.length(),
      )
    }
    let mut best = @dist.dot(q[:], doc_tokens[0][:])
    for j = 1; j < doc_tokens.length(); j = j + 1 {
      guard q.length() == doc_tokens[j].length() else {
        raise @moonrag.Refused::Mismatch(
          got=doc_tokens[j].length(),
          want=q.length(),
        )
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
      None =>
        match self.quantized.get(key) {
          Some(qm) => max_sim_quantized(query_tokens, qm)
          None => h.score
        }
    }
    rescored.push({ document: h.document, score: s, })
  }
  @moonrag.rank(rescored, limit)
}

///|
/// Full `Reranker` adapter pairing a `&@moonrag.MultiVectorEmbedder` with `ColbertScorer`.
pub struct ColbertReranker {
  embedder : &@moonrag.MultiVectorEmbedder
}

///|
pub fn ColbertReranker::new(
  embedder : &@moonrag.MultiVectorEmbedder,
) -> ColbertReranker {
  { embedder, }
}

///|
pub impl Reranker for ColbertReranker with fn rerank(self, query, hits, limit~) {
  if limit <= 0 || hits.is_empty() {
    return []
  }
  let q_mats = self.embedder.embed_tokens([query][:])
  guard q_mats.length() == 1 else {
    raise @moonrag.Refused::Empty(what="query token embeddings")
  }
  let texts = hits.map(fn(h) { h.document.text })
  let d_mats = self.embedder.embed_tokens(texts[:])
  let rescored : Array[@moonrag.Scored] = []
  for i, h in hits {
    let s = if i < d_mats.length() {
      max_sim(q_mats[0][:], d_mats[i][:])
    } else {
      h.score
    }
    rescored.push({ document: h.document, score: s, })
  }
  @moonrag.rank(rescored, limit)
}

///|
pub extend ColbertReranker with Reranker::{rerank}
