// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Auto-merging parent-child retriever and sentence-window expansion retriever.

///|
/// Wraps a child-chunk `&@moonrag.Retriever` and automatically promotes matched
/// siblings to their parent document when at least `merge_threshold` children
/// of the same parent appear in the candidate set.
pub struct ParentChildRetriever {
  inner : &@moonrag.Retriever
  index : @moonrag.ParentChildIndex
  fetch_limit : Int32
  merge_threshold : Int32
}

///|
pub fn ParentChildRetriever::new(
  inner : &@moonrag.Retriever,
  index : @moonrag.ParentChildIndex,
  fetch_limit~ : Int32 = 20,
  merge_threshold~ : Int32 = 1,
) -> ParentChildRetriever {
  { inner, index, fetch_limit, merge_threshold, }
}

///|
pub impl @moonrag.Retriever for ParentChildRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  if limit <= 0 {
    return []
  }
  let fetch = if self.fetch_limit > limit { self.fetch_limit } else { limit }
  let hits = self.inner.retrieve(query, limit=fetch)
  if self.merge_threshold <= 1 {
    return self.index.expand(hits[:], limit~)
  }
  // Count matched children per parent.
  let counts : Map[String, Int32] = Map([])
  for hit in hits {
    let hid = hit.document.id.unwrap_or(hit.document.text)
    if self.index.child_to_parent.get(hid) is Some(pid) {
      counts[pid] = counts.get(pid).unwrap_or(0) + 1
    }
  }
  let seen : Map[String, Bool] = Map([])
  let out : Array[@moonrag.Scored] = []
  for hit in hits {
    let hid = hit.document.id.unwrap_or(hit.document.text)
    match self.index.child_to_parent.get(hid) {
      Some(pid) if counts.get(pid).unwrap_or(0) >= self.merge_threshold =>
        if !seen.contains(pid) {
          seen[pid] = true
          match self.index.parents.get(pid) {
            Some(parent) => out.push({ document: parent, score: hit.score, })
            None => out.push(hit)
          }
        }
      _ =>
        if !seen.contains(hid) {
          seen[hid] = true
          out.push(hit)
        }
    }
  }
  @moonrag.rank(out, limit)
}

///|
pub extend ParentChildRetriever with @moonrag.Retriever::{retrieve}

///|
/// Expands each matched sentence chunk with `±window` neighboring sentences from
/// the same registered source document.
pub struct WindowRetriever {
  inner : &@moonrag.Retriever
  sentences_by_doc : Map[String, Array[String]]
  window : Int32
  separator : String
}

///|
pub fn WindowRetriever::new(
  inner : &@moonrag.Retriever,
  window~ : Int32 = 1,
  separator~ : String = " ",
) -> WindowRetriever {
  { inner, sentences_by_doc: Map([]), window, separator, }
}

///|
/// Register the ordered sentences belonging to `source_id`.
pub fn WindowRetriever::register(
  self : WindowRetriever,
  source_id : String,
  sentences : Array[String],
) -> Unit {
  self.sentences_by_doc[source_id] = sentences
}

///|
/// Expand a single hit if it carries `"source"` and `"sentence_index"` metadata.
fn WindowRetriever::expand_hit(
  self : WindowRetriever,
  hit : @moonrag.Scored,
) -> @moonrag.Scored {
  let source = match hit.document.str_meta("source") {
    Some(s) => s
    None => return hit
  }
  let sents = match self.sentences_by_doc.get(source) {
    Some(arr) => arr
    None => return hit
  }
  let idx = match hit.document.meta_of("sentence_index") {
    Some(@json.Json::Number(n, ..)) => n.to_int()
    _ => return hit
  }
  let start = if idx - self.window < 0 { 0 } else { idx - self.window }
  let end = if idx + self.window + 1 > sents.length() {
    sents.length()
  } else {
    idx + self.window + 1
  }
  if start >= end {
    return hit
  }
  let slice : Array[String] = []
  for i = start; i < end; i = i + 1 {
    slice.push(sents[i])
  }
  let expanded_text = slice.join(self.separator)
  let meta = hit.document.meta.copy()
  meta["window_start"] = @json.Json::number(
    start.to_double(),
    repr=start.to_string(),
  )
  meta["window_end"] = @json.Json::number(end.to_double(), repr=end.to_string())
  {
    document: { id: hit.document.id, text: expanded_text, meta, },
    score: hit.score,
  }
}

///|
pub impl @moonrag.Retriever for WindowRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let hits = self.inner.retrieve(query, limit~)
  hits.map(fn(hit) { self.expand_hit(hit) })
}

///|
pub extend WindowRetriever with @moonrag.Retriever::{retrieve}
