// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pure in-memory Okapi BM25 / BM25+ sparse lexical inverted index with
/// incremental insertion, removal, metadata filtering, and `Retriever` support.
struct SparseIndex {
  docs : Array[@moonrag.Document]
  tfs : Array[Map[String, Int32]]
  lens : Array[Int32]
  df : Map[String, Int32]
  mut total_len : Int32
  k1 : Double
  b : Double
  delta : Double
  filter : @moonrag.Filter?
}

///|
/// Create an empty `SparseIndex` (`delta = 0.0` for Okapi BM25; `delta > 0.0`,
/// typically `1.0`, for BM25+ term-frequency lower bounding).
pub fn SparseIndex::new(
  k1~ : Double = 1.5,
  b~ : Double = 0.75,
  delta~ : Double = 0.0,
  filter? : @moonrag.Filter,
) -> SparseIndex {
  {
    docs: [],
    tfs: [],
    lens: [],
    df: Map([]),
    total_len: 0,
    k1,
    b,
    delta,
    filter,
  }
}

///|
/// Number of indexed documents.
pub fn SparseIndex::length(self : SparseIndex) -> Int32 {
  self.docs.length()
}

///|
/// Index `document` (replaces any existing document carrying the same `id`).
pub fn SparseIndex::add(
  self : SparseIndex,
  document : @moonrag.Document,
) -> Unit {
  match document.id {
    Some(id) => ignore(self.remove(id))
    None => ()
  }
  let toks = tokenize(document.text)
  let tf : Map[String, Int32] = Map([])
  for tok in toks {
    tf[tok] = tf.get(tok).unwrap_or(0) + 1
  }
  for tok, _ in tf {
    self.df[tok] = self.df.get(tok).unwrap_or(0) + 1
  }
  self.docs.push(document)
  self.tfs.push(tf)
  self.lens.push(toks.length())
  self.total_len = self.total_len + toks.length()
}

///|
/// Remove the indexed document matching `id`. Returns `true` if removed.
pub fn SparseIndex::remove(self : SparseIndex, id : String) -> Bool {
  let mut found = -1
  for i = 0; i < self.docs.length(); i = i + 1 {
    if self.docs[i].id == Some(id) {
      found = i
      break
    }
  }
  if found < 0 {
    return false
  }
  let old_tf = self.tfs.remove(found)
  let old_len = self.lens.remove(found)
  ignore(self.docs.remove(found))
  self.total_len = self.total_len - old_len
  for tok, _ in old_tf {
    let cur = self.df.get(tok).unwrap_or(0) - 1
    if cur <= 0 {
      self.df.remove(tok)
    } else {
      self.df[tok] = cur
    }
  }
  true
}

///|
/// Search the inverted index for `query`, optionally narrowed by `filter`,
/// returning up to `limit` documents ranked by BM25/BM25+ score.
pub fn SparseIndex::search(
  self : SparseIndex,
  query : StringView,
  limit~ : Int32 = 5,
  filter? : @moonrag.Filter,
) -> Array[@moonrag.Scored] {
  if limit <= 0 || self.docs.length() == 0 {
    return []
  }
  let effective_filter = match filter {
    Some(_) => filter
    None => self.filter
  }
  let q_toks = tokenize(query.to_owned())
  if q_toks.is_empty() {
    return []
  }
  let n_docs = self.docs.length().to_double()
  let avg_len = if self.total_len == 0 {
    1.0
  } else {
    self.total_len.to_double() / n_docs
  }
  let hits : Array[@moonrag.Scored] = []
  for i = 0; i < self.docs.length(); i = i + 1 {
    let doc = self.docs[i]
    match effective_filter {
      Some(f) if !f.matches(doc) => continue
      _ => ()
    }
    let tf = self.tfs[i]
    let d_len = self.lens[i].to_double()
    let mut score = 0.0
    for qt in q_toks {
      match tf.get(qt) {
        None => ()
        Some(f_i) => {
          let f = f_i.to_double()
          let df_d = self.df.get(qt).unwrap_or(0).to_double()
          let idf = ln_approx((n_docs - df_d + 0.5) / (df_d + 0.5) + 1.0)
          let denom = f + self.k1 * (1.0 - self.b + self.b * (d_len / avg_len))
          let tf_part = f * (self.k1 + 1.0) / denom + self.delta
          score = score + idf * tf_part
        }
      }
    }
    if score > 0.0 {
      hits.push({ document: doc, score, })
    }
  }
  @moonrag.rank(hits, limit)
}

///|
pub impl @moonrag.Retriever for SparseIndex with fn retrieve(
  self,
  query,
  limit~,
) {
  self.search(query, limit~)
}

///|
pub extend SparseIndex with @moonrag.Retriever::{retrieve}

///|
fn tokenize(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut has_tok = false
  for c in text.to_lower() {
    if (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '-' ||
      c.to_int() >= 128 {
      buf.write_char(c)
      has_tok = true
    } else if has_tok {
      out.push(buf.to_string())
      buf.reset()
      has_tok = false
    }
  }
  if has_tok {
    out.push(buf.to_string())
  }
  out
}

///|
fn ln_approx(x : Double) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  let mut v = x
  let mut k = 0
  while v > 1.5 {
    v = v * 0.5
    k = k + 1
  }
  while v < 0.75 {
    v = v * 2.0
    k = k - 1
  }
  let y = (v - 1.0) / (v + 1.0)
  let y2 = y * y
  let mut term = y
  let mut sum = y
  for n = 1; n <= 9; n = n + 1 {
    term = term * y2
    sum = sum + term / (2 * n + 1).to_double()
  }
  2.0 * sum + k.to_double() * 0.6931471805599453
}
