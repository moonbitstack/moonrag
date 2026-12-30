// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Semantic breakpoint splitter: groups adjacent sentences whose embeddings
// stay similar and splits wherever similarity drops across a topic boundary.

///|
/// Breakpoint criterion for [`SemanticSplitter`].
#derive(Eq, Debug)
pub(all) enum SemanticBreakpoint {
  Threshold(Double)
  Percentile(Double)
  StdDev(Double)
  Gradient(Double)
}

///|
/// Split `sentences` at semantic topic boundaries where adjacent embedding
/// cosine similarity drops below `threshold`.
pub fn split_semantic(
  sentences : ArrayView[String],
  embeddings : ArrayView[Array[Double]],
  threshold~ : Double = 0.5,
) -> Array[String] {
  let n = sentences.length()
  if n == 0 {
    return []
  }
  if n == 1 || embeddings.length() != n {
    return [sentences.to_owned().join(" ")]
  }
  let chunks : Array[String] = []
  let group : Array[String] = [sentences[0]]
  for i = 1; i < n; i = i + 1 {
    let sim = pair_cosine(embeddings[i - 1], embeddings[i])
    if sim < threshold {
      chunks.push(group.join(" "))
      group.clear()
    }
    group.push(sentences[i])
  }
  if group.length() > 0 {
    chunks.push(group.join(" "))
  }
  chunks
}

///|
fn pair_cosine(a : ArrayView[Double], b : ArrayView[Double]) -> Double {
  let m = if a.length() < b.length() { a.length() } else { b.length() }
  if m == 0 {
    return 0.0
  }
  @moonrag.cosine_similarity(a[:m], b[:m]) catch {
    _ => 0.0
  }
}

///|
/// Stateful semantic splitter combining sentence segmentation, an `&@moonrag.Embedder`,
/// and a configurable [`SemanticBreakpoint`] criterion.
pub struct SemanticSplitter {
  embedder : &@moonrag.Embedder
  breakpoint : SemanticBreakpoint
}

///|
pub fn SemanticSplitter::new(
  embedder : &@moonrag.Embedder,
  breakpoint~ : SemanticBreakpoint = SemanticBreakpoint::Threshold(0.5),
) -> SemanticSplitter {
  { embedder, breakpoint, }
}

///|
/// Compute adjacent cosine distances (`1.0 - cosine_similarity`).
fn adjacent_distances(embeddings : ArrayView[Array[Double]]) -> Array[Double] {
  let dists : Array[Double] = []
  for i = 1; i < embeddings.length(); i = i + 1 {
    dists.push(1.0 - pair_cosine(embeddings[i - 1], embeddings[i]))
  }
  dists
}

///|
fn distance_cutoff(
  dists : ArrayView[Double],
  mode : SemanticBreakpoint,
) -> Double {
  if dists.is_empty() {
    return 1.0
  }
  match mode {
    SemanticBreakpoint::Threshold(sim_thr) => 1.0 - sim_thr
    SemanticBreakpoint::Percentile(pct) => {
      let sorted = dists.to_owned()
      sorted.sort()
      let clamped = if pct < 0.0 {
        0.0
      } else if pct > 100.0 {
        100.0
      } else {
        pct
      }
      let idx = ((sorted.length() - 1).to_double() * clamped / 100.0).to_int()
      sorted[idx]
    }
    SemanticBreakpoint::StdDev(factor) => {
      let mut sum = 0.0
      for d in dists {
        sum = sum + d
      }
      let mean = sum / dists.length().to_double()
      let mut var_sum = 0.0
      for d in dists {
        let diff = d - mean
        var_sum = var_sum + diff * diff
      }
      let std = (var_sum / dists.length().to_double()).sqrt()
      mean + factor * std
    }
    SemanticBreakpoint::Gradient(delta) => delta
  }
}

///|
/// Split `doc` into semantically coherent chunk documents using precomputed sentence vectors.
pub fn SemanticSplitter::split_with_vectors(
  self : SemanticSplitter,
  doc : @moonrag.Document,
  sentences : ArrayView[String],
  embeddings : ArrayView[Array[Double]],
) -> Array[@moonrag.Document] {
  let n = sentences.length()
  if n == 0 {
    return []
  }
  if n == 1 || embeddings.length() != n {
    return [doc.derived(0, sentences.to_owned().join(" "))]
  }
  let dists = adjacent_distances(embeddings)
  let cutoff = distance_cutoff(dists[:], self.breakpoint)
  let chunks : Array[@moonrag.Document] = []
  let group : Array[String] = [sentences[0]]
  let mut idx = 0
  for i = 0; i < dists.length(); i = i + 1 {
    let split_here = match self.breakpoint {
      SemanticBreakpoint::Gradient(delta) =>
        i > 0 && (dists[i] - dists[i - 1]).abs() >= delta
      _ => dists[i] > cutoff
    }
    if split_here {
      chunks.push(doc.derived(idx, group.join(" ")))
      idx = idx + 1
      group.clear()
    }
    group.push(sentences[i + 1])
  }
  if group.length() > 0 {
    chunks.push(doc.derived(idx, group.join(" ")))
  }
  chunks
}

///|
/// Split `doc` asynchronously by embedding its Unicode sentences with `self.embedder`.
pub async fn SemanticSplitter::split_async(
  self : SemanticSplitter,
  doc : @moonrag.Document,
) -> Array[@moonrag.Document] {
  let sentences : Array[String] = []
  for s in @segment.sentences(doc.text[:]) {
    let trimmed = s.trim().to_owned()
    if trimmed != "" {
      sentences.push(trimmed)
    }
  }
  if sentences.is_empty() {
    return []
  }
  let embeddings = self.embedder.embed(sentences[:])
  self.split_with_vectors(doc, sentences[:], embeddings[:])
}
