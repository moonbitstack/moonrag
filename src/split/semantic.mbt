// Semantic breakpoint splitter: groups adjacent sentences whose embeddings
// stay similar and splits wherever cosine similarity drops below `threshold`.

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
    let sim = cos_sim(embeddings[i - 1], embeddings[i])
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
fn cos_sim(a : ArrayView[Double], b : ArrayView[Double]) -> Double {
  let m = if a.length() < b.length() { a.length() } else { b.length() }
  if m == 0 {
    return 0.0
  }
  let mut dot = 0.0
  let mut na = 0.0
  let mut nb = 0.0
  for i = 0; i < m; i = i + 1 {
    dot = dot + a[i] * b[i]
    na = na + a[i] * a[i]
    nb = nb + b[i] * b[i]
  }
  let denom = (na * nb).sqrt()
  if denom == 0.0 {
    0.0
  } else {
    dot / denom
  }
}
