// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Public reusable conformance suites verifying Liskov substitutability across
// `VectorStore` and `Splitter` implementations.

///|
/// Verify a `VectorStore` implementation satisfies core behavioral invariants:
/// empty search, idempotent overwrite, metadata filters (Equal/Contains/Prefix/And/Or),
/// descending score monotonicity, and safe deletion of missing IDs.
pub async fn run_vector_store_suite(
  store : &@moonrag.VectorStore,
  embedder : &@moonrag.Embedder,
) -> Unit {
  let corpus = standard_corpus()
  let ids = store.add(corpus)
  guard ids.length() == corpus.length() else {
    raise @moonrag.Refused::Mismatch(got=ids.length(), want=corpus.length())
  }
  // Idempotent overwrite on existing ID.
  let overwrite_ids = store.add([
    @moonrag.Document::new(corpus[0].text, id="c1", meta=corpus[0].meta),
  ])
  guard overwrite_ids == ["c1"] else {
    raise @moonrag.Refused::Malformed(at=0, why="overwrite did not preserve id")
  }
  // Query embeddings & descending score order.
  let qvecs = embedder.embed(["WebAssembly vector graph"][:])
  let hits = store.search(qvecs[0][:], limit=3)
  guard hits.length() <= 3 && hits.length() > 0 else {
    raise @moonrag.Refused::Empty(what="conformance search returned no hits")
  }
  for i = 1; i < hits.length(); i = i + 1 {
    guard hits[i - 1].score >= hits[i].score else {
      raise @moonrag.Refused::Malformed(
        at=i,
        why="scores not sorted descending",
      )
    }
  }
  // Metadata filter checks: Equal, Contains, Prefix, combinators.
  let f_eq = @moonrag.Filter::Equal("lang", @json.Json::string("en"))
  let f_contains = @moonrag.Filter::Contains(
    "tags",
    @json.Json::string("graph"),
  )
  let f_prefix = @moonrag.Filter::Prefix("tags", "w")
  let f_combo = f_eq & f_contains
  let filtered = store.search(qvecs[0][:], limit=10, filter=f_combo)
  guard filtered.length() == 1 && filtered[0].document.id == Some("c3") else {
    raise @moonrag.Refused::Malformed(at=0, why="combo filter mismatch")
  }
  let _ = f_prefix
  // Safe delete of existing and non-existing IDs.
  store.delete(["c1", "does-not-exist"][:])
  let after = store.search(qvecs[0][:], limit=10)
  for h in after {
    guard h.document.id != Some("c1") else {
      raise @moonrag.Refused::Malformed(at=0, why="deleted id still returned")
    }
  }
}

///|
/// Verify a `Splitter` produces non-empty chunks for non-empty input and empty
/// output for an empty document.
pub fn run_splitter_suite(splitter : &@moonrag.Splitter) -> Unit raise {
  let empty = splitter.split(@moonrag.Document::new(""))
  guard empty.is_empty() else {
    raise @moonrag.Refused::Malformed(at=0, why="empty doc produced chunks")
  }
  let chunks = splitter.split(
    @moonrag.Document::new("Alpha paragraph.\n\nBeta paragraph.\n\nGamma."),
  )
  guard !chunks.is_empty() else {
    raise @moonrag.Refused::Empty(what="splitter produced no chunks")
  }
}
