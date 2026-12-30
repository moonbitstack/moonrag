// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// SPLADE learned sparse expansion vector inverted index with exact WAND
// (Weak AND) upper-bound dynamic pruning.

///|
/// A sparse lexical-expansion vector of `(term_id, weight)` pairs with positive weights.
pub(all) struct SpladeVector {
  entries : Array[(Int32, Float)]
}

///|
pub fn SpladeVector::new(entries : Array[(Int32, Float)]) -> SpladeVector {
  let positive : Array[(Int32, Float)] = []
  for pair in entries {
    if pair.1 > 0.0F {
      positive.push(pair)
    }
  }
  positive.sort_by(fn(a, b) { a.0.compare(b.0) })
  { entries: positive, }
}

///|
/// Exact dot product between two sorted `SpladeVector` values.
pub fn SpladeVector::dot(self : SpladeVector, other : SpladeVector) -> Double {
  let mut i = 0
  let mut j = 0
  let mut sum = 0.0
  while i < self.entries.length() && j < other.entries.length() {
    let (ti, wi) = self.entries[i]
    let (tj, wj) = other.entries[j]
    if ti == tj {
      sum = sum + wi.to_double() * wj.to_double()
      i = i + 1
      j = j + 1
    } else if ti < tj {
      i = i + 1
    } else {
      j = j + 1
    }
  }
  sum
}

///|
/// One posting in a term's inverted list.
struct Posting {
  doc_idx : Int32
  weight : Float
}

///|
/// Inverted index supporting learned sparse vectors with WAND exact top-K pruning.
pub struct SpladeIndex {
  docs : Array[@moonrag.Document]
  vectors : Array[SpladeVector]
  deleted : Array[Bool]
  id_to_idx : Map[String, Int32]
  postings : Map[Int32, Array[Posting]]
  max_weights : Map[Int32, Double]
}

///|
pub fn SpladeIndex::new() -> SpladeIndex {
  {
    docs: [],
    vectors: [],
    deleted: [],
    id_to_idx: Map([]),
    postings: Map([]),
    max_weights: Map([]),
  }
}

///|
/// Number of live (non-deleted) indexed documents.
pub fn SpladeIndex::len(self : SpladeIndex) -> Int32 {
  let mut count = 0
  for d in self.deleted {
    if !d {
      count = count + 1
    }
  }
  count
}

///|
/// Insert or replace `document` with its learned sparse `vector`.
pub fn SpladeIndex::add(
  self : SpladeIndex,
  document : @moonrag.Document,
  vector : SpladeVector,
) -> Unit {
  if document.id is Some(id) {
    ignore(self.remove(id))
  }
  let idx = self.docs.length()
  self.docs.push(document)
  self.vectors.push(vector)
  self.deleted.push(false)
  if document.id is Some(id) {
    self.id_to_idx[id] = idx
  }
  for pair in vector.entries {
    let (term_id, w) = pair
    let list = match self.postings.get(term_id) {
      Some(l) => l
      None => {
        let fresh : Array[Posting] = []
        self.postings[term_id] = fresh
        fresh
      }
    }
    list.push({ doc_idx: idx, weight: w, })
    let wd = w.to_double()
    let prev_max = self.max_weights.get(term_id).unwrap_or(0.0)
    if wd > prev_max {
      self.max_weights[term_id] = wd
    }
  }
}

///|
/// Mark the document with `id` deleted. Returns `true` if found and removed.
pub fn SpladeIndex::remove(self : SpladeIndex, id : String) -> Bool {
  match self.id_to_idx.get(id) {
    Some(idx) => {
      self.deleted[idx] = true
      self.id_to_idx.remove(id)
      true
    }
    None => false
  }
}

///|
/// Brute-force exact sparse dot-product search (used for differential verification).
pub fn SpladeIndex::search_exact(
  self : SpladeIndex,
  query : SpladeVector,
  limit~ : Int32 = 10,
  filter? : @moonrag.Filter,
) -> Array[@moonrag.Scored] {
  if limit <= 0 || query.entries.is_empty() {
    return []
  }
  let hits : Array[@moonrag.Scored] = []
  for i = 0; i < self.docs.length(); i = i + 1 {
    if self.deleted[i] {
      continue
    }
    if filter is Some(f) && !f.matches(self.docs[i]) {
      continue
    }
    let score = query.dot(self.vectors[i])
    if score > 0.0 {
      hits.push({ document: self.docs[i], score, })
    }
  }
  @moonrag.rank(hits, limit)
}

///|
priv struct WandCursor {
  list : Array[Posting]
  mut pos : Int32
  q_weight : Double
  ub : Double
}

///|
fn WandCursor::doc(self : WandCursor) -> Int32 {
  if self.pos < self.list.length() {
    self.list[self.pos].doc_idx
  } else {
    0x7fff_ffff
  }
}

///|
fn WandCursor::advance_to(self : WandCursor, target : Int32) -> Unit {
  while self.pos < self.list.length() && self.list[self.pos].doc_idx < target {
    self.pos = self.pos + 1
  }
}

///|
/// Exact top-K search using WAND (Weak AND) upper-bound dynamic pruning.
/// Returns `(results, evaluated_doc_count)` so tests can verify pruning effectiveness.
pub fn SpladeIndex::search_wand(
  self : SpladeIndex,
  query : SpladeVector,
  limit~ : Int32 = 10,
  filter? : @moonrag.Filter,
) -> (Array[@moonrag.Scored], Int32) {
  if limit <= 0 || query.entries.is_empty() {
    return ([], 0)
  }
  let cursors : Array[WandCursor] = []
  for pair in query.entries {
    let (term_id, qw) = pair
    if self.postings.get(term_id) is Some(list) && !list.is_empty() {
      let qwd = qw.to_double()
      let max_w = self.max_weights.get(term_id).unwrap_or(0.0)
      cursors.push({ list, pos: 0, q_weight: qwd, ub: qwd * max_w, })
    }
  }
  if cursors.is_empty() {
    return ([], 0)
  }
  let top_scores : Array[(Double, Int32)] = []
  let mut evaluated = 0
  let max_doc = 0x7fff_ffff
  while true {
    cursors.sort_by(fn(a, b) { a.doc().compare(b.doc()) })
    if cursors[0].doc() == max_doc {
      break
    }
    let threshold = if top_scores.length() < limit {
      0.0
    } else {
      top_scores[top_scores.length() - 1].0
    }
    let mut ub_sum = 0.0
    let mut pivot = -1
    for i = 0; i < cursors.length(); i = i + 1 {
      if cursors[i].doc() == max_doc {
        break
      }
      ub_sum = ub_sum + cursors[i].ub
      if ub_sum > threshold || (top_scores.length() < limit && ub_sum > 0.0) {
        pivot = i
        break
      }
    }
    if pivot < 0 {
      break
    }
    let pivot_doc = cursors[pivot].doc()
    if cursors[0].doc() == pivot_doc {
      // Evaluate candidate document exactly.
      let mut score = 0.0
      for c in cursors {
        if c.doc() == pivot_doc {
          score = score + c.q_weight * c.list[c.pos].weight.to_double()
          c.pos = c.pos + 1
        }
      }
      evaluated = evaluated + 1
      if !self.deleted[pivot_doc] &&
        (match filter {
          Some(f) => f.matches(self.docs[pivot_doc])
          None => true
        }) &&
        score > 0.0 {
        top_scores.push((score, pivot_doc))
        top_scores.sort_by(fn(a, b) {
          let cmp = b.0.compare(a.0)
          if cmp != 0 {
            cmp
          } else {
            a.1.compare(b.1)
          }
        })
        if top_scores.length() > limit {
          ignore(top_scores.pop())
        }
      }
    } else {
      cursors[0].advance_to(pivot_doc)
    }
  }
  let hits : Array[@moonrag.Scored] = []
  for pair in top_scores {
    hits.push({ document: self.docs[pair.1], score: pair.0, })
  }
  (hits, evaluated)
}
