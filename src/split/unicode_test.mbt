///|
test "normalize_text and grapheme_count handle combining marks and ZWJ emoji" {
  let nfd = "cafe\u{0301}"
  let nfc = @split.normalize_text(nfd[:])
  assert_eq(nfc, "café")
  assert_eq(@split.grapheme_count(nfd[:]), 4)
  assert_eq(@split.grapheme_count(nfc[:]), 4)

  let nfkc = @split.normalize_text("ﬁle ①"[:], form=NFKC)
  assert_eq(nfkc, "file 1")

  let family = "👨‍👩‍👧‍👦"
  assert_eq(@split.grapheme_count(family[:]), 1)
}

///|
test "UnicodeSplitter splits multilingual CJK and English sentences and normalizes NFD input" {
  let splitter = @split.UnicodeSplitter::new(chunk_size=6, chunk_overlap=0)
  let chunks = splitter.split_text("第一句。第二句！Cafe\u{0301}?")
  assert_eq(chunks, ["第一句。", "第二句！", "Café?"])

  let unnormalized = @split.UnicodeSplitter::new(
    chunk_size=20,
    chunk_overlap=0,
    normalize_form=None,
  )
  assert_eq(unnormalized.split_text("Cafe\u{0301}"), ["Cafe\u{0301}"])
}

///|
test "UnicodeSplitter never splits mid-grapheme even on oversized sentences" {
  let family = "👨‍👩‍👧‍👦"
  let splitter = @split.UnicodeSplitter::new(
    chunk_size=2,
    chunk_overlap=0,
    strip_whitespace=false,
  )
  let chunks = splitter.split_text("A" + family + "B" + family)
  assert_eq(chunks, ["A" + family, "B" + family])
}

///|
test "UnicodeSplitter supports Word, Grapheme, overlap, start_index, and Splitter trait" {
  let word_splitter = @split.UnicodeSplitter::new(
    chunk_size=6,
    chunk_overlap=2,
    unit=Word,
    add_start_index=true,
  )
  let doc = @moonrag.Document::new("one two three", id="u1")
  let as_trait : &@moonrag.Splitter = word_splitter
  let docs = as_trait.split(doc)
  assert_true(docs.length() >= 2)
  assert_eq(docs[0].text, "one")
  assert_eq(docs[0].meta.get("start_index"), Some(Json::number(0.0)))

  let graph_splitter = @split.UnicodeSplitter::new(
    chunk_size=2,
    chunk_overlap=1,
    unit=Grapheme,
    strip_whitespace=false,
  )
  assert_eq(graph_splitter.split_text("e\u{0301}ab"), ["éa", "ab"])
}

///|
test "UnicodeSplitter::new validates chunk_size and chunk_overlap" {
  let r_empty : Result[@split.UnicodeSplitter, Error] = Ok(
    @split.UnicodeSplitter::new(chunk_size=0),
  ) catch {
    e => Err(e)
  }
  assert_true(r_empty is Err(@moonrag.Refused::Empty(_)))

  let r_exceed : Result[@split.UnicodeSplitter, Error] = Ok(
    @split.UnicodeSplitter::new(chunk_size=4, chunk_overlap=5),
  ) catch {
    e => Err(e)
  }
  assert_true(r_exceed is Err(@moonrag.Refused::Exceeded(_)))
}
