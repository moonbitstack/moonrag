///|
test "Wave8 moonrag: BM25, RRF, ColBERT, ParentChild, SelfQuery" {
  // BM25 ranks exact term hit first
  let bm = @moonrag.Bm25Index::new()
  bm.add(@moonrag.Document::new("error E4092 disk quota exceeded", id="d1"))
  bm.add(@moonrag.Document::new("general overview of storage systems", id="d2"))
  let bhits = bm.search("E4092 quota", limit=2)
  assert_eq(bhits.length(), 1)
  assert_eq(bhits[0].document.id, Some("d1"))

  // RRF fuses dual ranked lists promoting overlap
  let d_a = @moonrag.Document::new("alpha", id="a")
  let d_b = @moonrag.Document::new("beta", id="b")
  let d_c = @moonrag.Document::new("gamma", id="c")
  let fused = @moonrag.rrf_fuse(
    [
      [{ document: d_a, score: 1.0, }, { document: d_b, score: 0.9, }],
      [{ document: d_b, score: 1.0, }, { document: d_c, score: 0.9, }],
    ],
    limit=3,
  )
  assert_eq(fused[0].document.id, Some("b"))

  // ColBERT MaxSim exact calculation
  let ms = @moonrag.colbert_max_sim([[1.0, 0.0], [0.0, 1.0]], [
    [1.0, 0.0],
    [0.5, 0.5],
  ])
  assert_true((ms - 1.5).abs() < 1.0e-9)

  // ParentChild expansion deduplicates siblings preserving best score order
  let pci = @moonrag.ParentChildIndex::new()
  let parent = @moonrag.Document::new("full parent doc", id="p1")
  pci.register(parent, ["c1", "c2"])
  let expanded = pci.expand(
    [
      { document: @moonrag.Document::new("part1", id="c1"), score: 0.9, },
      { document: @moonrag.Document::new("part2", id="c2"), score: 0.8, },
    ],
    limit=5,
  )
  assert_eq(expanded.length(), 1)
  assert_eq(expanded[0].document.id, Some("p1"))

  // SelfQuery only extracts allow-listed metadata keys
  let sq = @moonrag.parse_self_query("architecture author=alice secret=drop", [
    "author",
  ])
  assert_eq(sq.query, "architecture secret=drop")
  assert_true(sq.filter is Some(@moonrag.Filter::Equal("author", _)))
}
