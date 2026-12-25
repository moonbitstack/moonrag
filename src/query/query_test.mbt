// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct MapRetriever {
  table : Map[String, Array[@moonrag.Scored]]
}

///|
impl @moonrag.Retriever for MapRetriever with fn retrieve(self, query, limit~) {
  match self.table.get(query) {
    Some(hits) => @moonrag.rank(hits, limit)
    None => []
  }
}

///|
async test "MultiQueryRetriever, HydeRetriever, and StepBackRetriever transform queries" {
  let d1 = @moonrag.Document::new("kv cache quantization", id="d1")
  let d2 = @moonrag.Document::new("transformer attention memory", id="d2")
  let inner : MapRetriever = {
    table: Map([
      ("q", [{ document: d1, score: 0.7, }]),
      ("q alt", [{ document: d2, score: 0.9, }, { document: d1, score: 0.8, }]),
      ("hypothetical answer", [{ document: d2, score: 0.95, }]),
      ("broad concept", [{ document: d2, score: 0.85, }]),
    ]),
  }

  let mq = @query.MultiQueryRetriever::new(
    inner,
    @query.FnTextGen::new(fn(_) { "q alt\n" }),
  )
  let mq_hits = mq.retrieve("q", limit=2)
  assert_eq(mq_hits[0].document.id, Some("d1"))
  assert_eq(mq_hits.length(), 2)

  let hyde = @query.HydeRetriever::new(
    inner,
    @query.FnTextGen::new(fn(_) { "hypothetical answer" }),
  )
  let h_hits = hyde.retrieve("q", limit=1)
  assert_eq(h_hits[0].document.id, Some("d2"))

  let sb = @query.StepBackRetriever::new(
    inner,
    @query.FnTextGen::new(fn(_) { "broad concept" }),
  )
  let sb_hits = sb.retrieve("q", limit=2)
  assert_eq(sb_hits.length(), 2)
}

///|
test "compile_self_query validates schema fields and leaves unknown keys in text" {
  let schema : Array[@query.FieldSpec] = [
    @query.FieldSpec::new("author", Text),
    @query.FieldSpec::new("year", Number),
    @query.FieldSpec::new("public", Flag),
  ]
  let sq = @query.compile_self_query(
    "graph rag author=alice year>=2025 public=true bogus=evil",
    schema[:],
  )
  assert_eq(sq.query, "graph rag bogus=evil")
  match sq.filter {
    None => fail("expected compiled filter")
    Some(f) => {
      let ok_doc = @moonrag.Document::new("ok", id="1")
        .set_meta("author", Json::string("alice"))
        .set_meta("year", Json::number(2026.0))
        .set_meta("public", Json::boolean(true))
      let old_doc = @moonrag.Document::new("old", id="2")
        .set_meta("author", Json::string("alice"))
        .set_meta("year", Json::number(2024.0))
        .set_meta("public", Json::boolean(true))
      assert_true(f.matches(ok_doc))
      assert_false(f.matches(old_doc))
    }
  }
}
