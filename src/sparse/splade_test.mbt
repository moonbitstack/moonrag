// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "SpladeIndex WAND matches brute-force exact top-K" {
  let idx = @sparse.SpladeIndex::new()
  for i = 0; i < 30; i = i + 1 {
    let doc = @moonrag.Document::new(
      "doc " + i.to_string(),
      id="d" + i.to_string(),
    )
    let entries : Array[(Int32, Float)] = [
      (i % 5, 0.5F),
      (i % 7 + 10, Float::from_int(i % 4 + 1) * 0.25F),
    ]
    if i == 17 {
      entries.push((42, 9.0F))
    }
    if i == 23 {
      entries.push((42, 5.0F))
      entries.push((99, 6.0F))
    }
    idx.add(doc, @sparse.SpladeVector::new(entries))
  }
  let query = @sparse.SpladeVector::new([(42, 2.0F), (99, 1.5F), (1, 0.3F)])
  let exact = idx.search_exact(query, limit=5)
  let (wand, evaluated) = idx.search_wand(query, limit=5)
  assert_eq(wand.length(), exact.length())
  for i = 0; i < exact.length(); i = i + 1 {
    assert_eq(wand[i].document.id, exact[i].document.id)
    assert_true((wand[i].score - exact[i].score).abs() < 1.0e-6)
  }
  assert_true(evaluated <= idx.len())
}

///|
test "SpladeIndex supports deletion and metadata filtering" {
  let idx = @sparse.SpladeIndex::new()
  idx.add(
    @moonrag.Document::new(
      "alpha",
      id="a",
      meta=Map([("kind", @json.Json::string("code"))]),
    ),
    @sparse.SpladeVector::new([(1, 3.0F)]),
  )
  idx.add(
    @moonrag.Document::new(
      "beta",
      id="b",
      meta=Map([("kind", @json.Json::string("note"))]),
    ),
    @sparse.SpladeVector::new([(1, 5.0F)]),
  )
  let q = @sparse.SpladeVector::new([(1, 1.0F)])
  let f = @moonrag.Filter::Equal("kind", @json.Json::string("code"))
  let (filtered, _) = idx.search_wand(q, limit=5, filter=f)
  assert_eq(filtered.length(), 1)
  assert_eq(filtered[0].document.id, Some("a"))
  assert_true(idx.remove("b"))
  let (after, _) = idx.search_wand(q, limit=5)
  assert_eq(after.length(), 1)
  assert_eq(after[0].document.id, Some("a"))
}
