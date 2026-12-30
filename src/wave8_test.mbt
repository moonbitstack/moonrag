///|
test "Wave8 moonrag: ParentChild, SelfQuery" {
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
