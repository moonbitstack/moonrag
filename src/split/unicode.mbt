// Unicode-aware normalization and UAX #29 multilingual segmentation backed by moonucd.

///|
/// Normalize `text` using the selected Unicode normalization form (`NFC` by default).
pub fn normalize_text(
  text : StringView,
  form~ : @normalize.Form = @normalize.Form::NFC,
) -> String {
  @normalize.normalize(form, text)
}

///|
/// Count extended grapheme clusters in `text` (UAX #29).
pub fn grapheme_count(text : StringView) -> Int32 {
  @segment.grapheme_clusters(text).length()
}

///|
/// Boundary granularity used by `UnicodeSplitter`.
#derive(Eq, Debug)
pub(all) enum UnicodeUnit {
  Sentence
  Word
  Grapheme
}

///|
/// Cuts multilingual text along Unicode UAX #29 boundaries (sentences, words, grapheme clusters)
/// after optional normalization, never splitting inside a combining sequence or ZWJ emoji cluster.
pub struct UnicodeSplitter {
  chunk_size : Int32
  chunk_overlap : Int32
  unit : UnicodeUnit
  normalize_form : @normalize.Form?
  strip_whitespace : Bool
  add_start_index : Bool
  measure : (StringView) -> Int32
}

///|
/// Create a Unicode-aware splitter measuring in extended grapheme clusters unless `measure` is
/// supplied.
///
/// Raises `Empty` when `chunk_size` is not positive, and `Exceeded` when `chunk_overlap` is negative
/// or larger than `chunk_size`.
pub fn UnicodeSplitter::new(
  chunk_size~ : Int32 = 1000,
  chunk_overlap~ : Int32 = 100,
  unit~ : UnicodeUnit = Sentence,
  normalize_form~ : @normalize.Form? = Some(@normalize.Form::NFC),
  strip_whitespace~ : Bool = true,
  add_start_index~ : Bool = false,
  measure? : (StringView) -> Int32,
) -> UnicodeSplitter raise {
  guard chunk_size > 0 else { raise @moonrag.Refused::Empty(what="chunk_size") }
  guard chunk_overlap >= 0 && chunk_overlap <= chunk_size else {
    raise @moonrag.Refused::Exceeded(limit=chunk_size, got=chunk_overlap)
  }
  {
    chunk_size,
    chunk_overlap,
    unit,
    normalize_form,
    strip_whitespace,
    add_start_index,
    measure: measure.unwrap_or(grapheme_count),
  }
}

///|
/// Decompose an oversized segment into words, and any still-oversized word into grapheme clusters.
fn UnicodeSplitter::decompose_words_and_graphemes(
  self : UnicodeSplitter,
  text : String,
  out : Array[String],
) -> Unit {
  for word in @segment.words(text[:]) {
    if (self.measure)(word[:]) <= self.chunk_size {
      out.push(word)
    } else {
      for cluster in @segment.grapheme_clusters(word[:]) {
        out.push(cluster)
      }
    }
  }
}

///|
/// Segment normalized text into atomic pieces respecting `self.unit` and `self.chunk_size`.
fn UnicodeSplitter::segment_units(
  self : UnicodeSplitter,
  text : String,
) -> Array[String] {
  let out : Array[String] = []
  match self.unit {
    Sentence =>
      for sentence in @segment.sentences(text[:]) {
        if (self.measure)(sentence[:]) <= self.chunk_size {
          out.push(sentence)
        } else {
          self.decompose_words_and_graphemes(sentence, out)
        }
      }
    Word => self.decompose_words_and_graphemes(text, out)
    Grapheme =>
      for cluster in @segment.grapheme_clusters(text[:]) {
        out.push(cluster)
      }
  }
  out
}

///|
/// Normalize `text` (when configured) and split it into chunks along UAX #29 boundaries.
pub fn UnicodeSplitter::split_text(
  self : UnicodeSplitter,
  text : String,
) -> Array[String] {
  if text == "" {
    return []
  }
  let normalized = match self.normalize_form {
    Some(form) => @normalize.normalize(form, text[:])
    None => text
  }
  let pieces = self.segment_units(normalized)
  merge_pieces(
    self.chunk_size,
    self.chunk_overlap,
    self.measure,
    self.strip_whitespace,
    pieces,
    "",
  )
}

///|
/// Split `text` into chunks paired with their starting UTF-16 offset in the normalized text.
pub fn UnicodeSplitter::split_with_offsets(
  self : UnicodeSplitter,
  text : String,
) -> Array[(String, Int32)] {
  if text == "" {
    return []
  }
  let normalized = match self.normalize_form {
    Some(form) => @normalize.normalize(form, text[:])
    None => text
  }
  let pieces = self.split_text(normalized)
  let out : Array[(String, Int32)] = []
  let mut index = 0
  let mut previous_len = 0
  for piece in pieces {
    let offset = index + previous_len - self.chunk_overlap
    let start = find_from(normalized, piece, offset)
    out.push((piece, start))
    index = start
    previous_len = piece.length()
  }
  out
}

///|
pub impl @moonrag.Splitter for UnicodeSplitter with fn split(self, document) {
  let chunks : Array[@moonrag.Document] = []
  if self.add_start_index {
    for i, entry in self.split_with_offsets(document.text) {
      chunks.push(document.derived(i, entry.0, start_index=entry.1))
    }
  } else {
    for i, piece in self.split_text(document.text) {
      chunks.push(document.derived(i, piece))
    }
  }
  chunks
}

///|
pub extend UnicodeSplitter with @moonrag.Splitter::{split}
