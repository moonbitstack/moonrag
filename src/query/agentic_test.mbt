// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async test "CragRetriever filters noise and triggers fallback decomposition" {
  let embedder = @moonrag.HashingEmbedder::new(dimension=64)
  let noisy_store = @moonrag.InMemoryVectorStore::new(embedder)
  ignore(
    noisy_store.add([
      @moonrag.Document::new("unrelated weather forecast rain", id="noise"),
    ]),
  )
  let fallback_store = @moonrag.InMemoryVectorStore::new(embedder)
  ignore(
    fallback_store.add([
      @moonrag.Document::new("Leiden graph community detection", id="good1"),
      @moonrag.Document::new("ColBERT MaxSim late interaction", id="good2"),
    ]),
  )
  let crag = @query.CragRetriever::new(
    @moonrag.SimilarityRetriever::new(embedder, noisy_store),
    @query.LexicalGrader::new(correct_threshold=0.3, ambiguous_threshold=0.1),
    fallback=@moonrag.SimilarityRetriever::new(embedder, fallback_store),
  )
  let hits = @moonrag.Retriever::retrieve(
    crag,
    "Leiden community and ColBERT MaxSim",
    limit=2,
  )
  assert_eq(hits.length(), 2)
  for h in hits {
    assert_true(h.document.id != Some("noise"))
    assert_true(h.document.str_meta("crag_grade") is Some(_))
  }
}

///|
test "field_specs_schema builds valid moonschema object" {
  let specs = [
    @query.FieldSpec::new("lang", @query.FieldKind::Text),
    @query.FieldSpec::new("year", @query.FieldKind::Number),
  ]
  let schema = @query.field_specs_schema(specs[:])
  assert_true(schema.asserts_validation())
}
