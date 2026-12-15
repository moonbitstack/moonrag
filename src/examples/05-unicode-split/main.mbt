///|
/// Unicode normalization, grapheme counting, and UAX #29 multilingual splitting.
///
///     moon run src/examples/05-unicode-split --target native
#coverage.skip
fn main raise {
  let nfd = "cafe\u{0301}"
  let nfc = @split.normalize_text(nfd[:])
  let nfkc = @split.normalize_text("ﬁle ①"[:], form=NFKC)
  let family = "👨‍👩‍👧‍👦"
  let family_graphemes = @split.grapheme_count(family[:])
  println("NFC: \{nfc}, graphemes: \{@split.grapheme_count(nfd[:])}")
  println("NFKC: \{nfkc}")
  println("ZWJ emoji graphemes: \{family_graphemes}")

  let sentence_splitter = @split.UnicodeSplitter::new(
    chunk_size=6,
    chunk_overlap=0,
    unit=@split.UnicodeUnit::Sentence,
  )
  let sentence_chunks = sentence_splitter.split_text(
    "第一句。第二句！Cafe\u{0301}?",
  )
  let joined = sentence_chunks.join(" | ")
  println("sentence chunks (\{sentence_chunks.length()}): \{joined}")

  let word_splitter = @split.UnicodeSplitter::new(
    chunk_size=8,
    chunk_overlap=2,
    unit=@split.UnicodeUnit::Word,
    add_start_index=true,
  )
  let doc = @moonrag.Document::new("one two three four", id="unicode.txt")
  for chunk in word_splitter.split(doc) {
    let id = chunk.id.unwrap_or("?")
    let start = match chunk.meta.get("start_index") {
      Some(Number(n, ..)) => n.to_int().to_string()
      _ => "?"
    }
    println("[\{id}] start=\{start}: \{chunk.text}")
  }
}
