// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Corrective RAG (CRAG) and Self-RAG agentic retrieval controller.
// Grades initial hits, strips irrelevant noise, and triggers query decomposition
// + fallback retrieval when initial evidence is ambiguous or incorrect.

///|
/// Three-way relevance verdict assigned to retrieved documents.
#derive(Eq, @debug.Debug)
pub(all) enum RelevanceGrade {
  Correct
  Ambiguous
  Incorrect
}

///|
/// String label stored in `crag_grade` document metadata.
pub fn RelevanceGrade::label(self : RelevanceGrade) -> String {
  match self {
    Correct => "correct"
    Ambiguous => "ambiguous"
    Incorrect => "incorrect"
  }
}

///|
/// Grade a single `(query, document)` pair.
pub(open) trait RelevanceGrader {
  async fn grade(Self, query : String, doc : @moonrag.Document) -> (
    RelevanceGrade,
    Double,
  )
}

///|
/// Deterministic lexical-overlap grader (useful offline and for tests).
pub struct LexicalGrader {
  correct_threshold : Double
  ambiguous_threshold : Double
}

///|
pub fn LexicalGrader::new(
  correct_threshold~ : Double = 0.4,
  ambiguous_threshold~ : Double = 0.15,
) -> LexicalGrader {
  { correct_threshold, ambiguous_threshold, }
}

///|
fn query_terms(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut has = false
  for c in text.to_lower() {
    if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c.to_int() >= 128 {
      buf.write_char(c)
      has = true
    } else if has {
      let tok = buf.to_string()
      if !out.contains(tok) {
        out.push(tok)
      }
      buf.reset()
      has = false
    }
  }
  if has {
    let tok = buf.to_string()
    if !out.contains(tok) {
      out.push(tok)
    }
  }
  out
}

///|
pub impl RelevanceGrader for LexicalGrader with fn grade(self, query, doc) {
  let qterms = query_terms(query)
  if qterms.is_empty() {
    return (Ambiguous, 0.0)
  }
  let dlower = doc.text.to_lower()
  let mut hits = 0
  for t in qterms {
    if dlower.contains(t) {
      hits = hits + 1
    }
  }
  let ratio = hits.to_double() / qterms.length().to_double()
  if ratio >= self.correct_threshold {
    (Correct, ratio)
  } else if ratio >= self.ambiguous_threshold {
    (Ambiguous, ratio)
  } else {
    (Incorrect, ratio)
  }
}

///|
pub extend LexicalGrader with RelevanceGrader::{grade}

///|
/// Decompose a complex query into sub-queries using `&TextGen` (or heuristic splitting).
pub async fn decompose_query(
  query : String,
  generator? : &TextGen,
) -> Array[String] {
  match generator {
    Some(gen) => {
      let raw = gen.generate(
        "Split this question into concise independent sub-questions, one per line:\n" +
        query,
      )
      let out : Array[String] = []
      for line_v in raw.split("\n") {
        let line = line_v.trim().to_owned()
        if line != "" {
          out.push(line)
        }
      }
      if out.is_empty() {
        [query]
      } else {
        out
      }
    }
    None => {
      let out : Array[String] = []
      for part_v in query.split(" and ") {
        let part = part_v.trim().to_owned()
        if part != "" {
          out.push(part)
        }
      }
      if out.is_empty() {
        [query]
      } else {
        out
      }
    }
  }
}

///|
fn annotate_hit(
  hit : @moonrag.Scored,
  grade : RelevanceGrade,
  confidence : Double,
) -> @moonrag.Scored {
  let meta = hit.document.meta.copy()
  meta["crag_grade"] = @json.Json::string(grade.label())
  meta["crag_confidence"] = @json.Json::number(confidence)
  {
    document: { id: hit.document.id, text: hit.document.text, meta, },
    score: hit.score,
  }
}

///|
/// Self-reflective corrective retriever (`CRAG` + `Self-RAG`).
pub struct CragRetriever {
  primary : &@moonrag.Retriever
  fallback : &@moonrag.Retriever?
  grader : &RelevanceGrader
  generator : &TextGen?
  rrf_k : Double
}

///|
pub fn CragRetriever::new(
  primary : &@moonrag.Retriever,
  grader : &RelevanceGrader,
  fallback? : &@moonrag.Retriever,
  generator? : &TextGen,
  rrf_k~ : Double = 60.0,
) -> CragRetriever {
  { primary, fallback, grader, generator, rrf_k, }
}

///|
pub impl @moonrag.Retriever for CragRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  if limit <= 0 {
    return []
  }
  let initial = self.primary.retrieve(query, limit~)
  let correct : Array[@moonrag.Scored] = []
  let ambiguous : Array[@moonrag.Scored] = []
  for hit in initial {
    let (grade, conf) = self.grader.grade(query, hit.document)
    match grade {
      Correct => correct.push(annotate_hit(hit, Correct, conf))
      Ambiguous => ambiguous.push(annotate_hit(hit, Ambiguous, conf))
      Incorrect => ()
    }
  }
  if correct.length() >= limit {
    return @moonrag.rank(correct, limit)
  }
  // If evidence is insufficient, decompose and consult fallback retriever.
  let sub_queries = decompose_query(query, generator?=self.generator)
  let lists : Array[Array[@moonrag.Scored]] = []
  if !correct.is_empty() {
    lists.push(correct)
  }
  if !ambiguous.is_empty() {
    lists.push(ambiguous)
  }
  match self.fallback {
    Some(fb) =>
      for sq in sub_queries {
        let fb_hits = fb.retrieve(sq, limit~)
        let kept : Array[@moonrag.Scored] = []
        for hit in fb_hits {
          let (grade, conf) = self.grader.grade(sq, hit.document)
          if grade != Incorrect {
            kept.push(annotate_hit(hit, grade, conf))
          }
        }
        if !kept.is_empty() {
          lists.push(kept)
        }
      }
    None => ()
  }
  if lists.is_empty() {
    return []
  }
  @moonrag.rrf_fuse(lists[:], limit~, k=self.rrf_k)
}

///|
pub extend CragRetriever with @moonrag.Retriever::{retrieve}
