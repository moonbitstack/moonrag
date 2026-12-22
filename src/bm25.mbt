// Pure in-memory Okapi BM25 sparse lexical index for exact-term and hybrid retrieval.

///|
/// Okapi BM25 sparse inverted index over [`Document`] items.
pub struct Bm25Index {
  docs : Array[Document]
  tfs : Array[Map[String, Int32]]
  lens : Array[Int32]
  df : Map[String, Int32]
  mut total_len : Int32
  k1 : Double
  b : Double
}

///|
/// Create an empty [`Bm25Index`] with standard Okapi parameters (`k1 = 1.5`, `b = 0.75`).
pub fn Bm25Index::new(k1~ : Double = 1.5, b~ : Double = 0.75) -> Bm25Index {
  { docs: [], tfs: [], lens: [], df: Map([]), total_len: 0, k1, b, }
}

///|
/// Number of indexed documents.
pub fn Bm25Index::length(self : Bm25Index) -> Int32 {
  self.docs.length()
}

///|
/// Add a document to the inverted index.
pub fn Bm25Index::add(self : Bm25Index, doc : Document) -> Unit {
  let toks = bm25_tokens(doc.text)
  let tf : Map[String, Int32] = Map([])
  for t in toks {
    tf[t] = tf.get(t).unwrap_or(0) + 1
  }
  for t, _ in tf {
    self.df[t] = self.df.get(t).unwrap_or(0) + 1
  }
  self.docs.push(doc)
  self.tfs.push(tf)
  self.lens.push(toks.length())
  self.total_len = self.total_len + toks.length()
}

///|
/// Search the index for `query`, returning up to `limit` scored documents.
pub fn Bm25Index::search(
  self : Bm25Index,
  query : StringView,
  limit~ : Int32 = 5,
) -> Array[Scored] {
  if limit <= 0 || self.docs.length() == 0 {
    return []
  }
  let q_toks = bm25_tokens(query.to_owned())
  let n_docs = self.docs.length().to_double()
  let avg_len = if self.total_len == 0 {
    1.0
  } else {
    self.total_len.to_double() / n_docs
  }
  let hits : Array[Scored] = []
  for i = 0; i < self.docs.length(); i = i + 1 {
    let tf = self.tfs[i]
    let d_len = self.lens[i].to_double()
    let mut score = 0.0
    for qt in q_toks {
      match tf.get(qt) {
        None => ()
        Some(f_i) => {
          let f = f_i.to_double()
          let df_d = self.df.get(qt).unwrap_or(0).to_double()
          let idf = rag_ln((n_docs - df_d + 0.5) / (df_d + 0.5) + 1.0)
          let denom = f + self.k1 * (1.0 - self.b + self.b * (d_len / avg_len))
          score = score + idf * (f * (self.k1 + 1.0)) / denom
        }
      }
    }
    if score > 0.0 {
      hits.push({ document: self.docs[i], score, })
    }
  }
  rank(hits, limit)
}

///|
fn bm25_tokens(text : String) -> Array[String] {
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
fn rag_ln(x : Double) -> Double {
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
