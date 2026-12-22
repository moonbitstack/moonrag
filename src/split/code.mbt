// Syntax-aware code chunker: splits source files along top-level declaration
// boundaries so functions and structs are not sliced mid-header.

///|
/// Split `source` into chunks respecting top-level declaration boundaries and
/// keeping each chunk under `max_chars` when possible.
pub fn split_code(
  source : StringView,
  max_chars~ : Int32 = 800,
) -> Array[String] {
  let limit = if max_chars <= 0 { 800 } else { max_chars }
  let text = source.to_owned()
  if text.trim() == "" {
    return []
  }
  let blocks : Array[String] = []
  let cur = StringBuilder()
  let mut depth = 0
  let mut has_line = false
  for line_view in text.split("\n") {
    let line = line_view.to_owned()
    let trimmed = line.trim()
    let is_decl = depth == 0 && is_top_decl(trimmed)
    if is_decl && has_line {
      let block = cur.to_string().trim().to_owned()
      if block != "" {
        blocks.push(block)
      }
      cur.reset()
      has_line = false
    }
    if has_line {
      cur.write_char('\n')
    }
    cur.write_string(line)
    has_line = true
    for c in line {
      if c == '{' {
        depth = depth + 1
      } else if c == '}' && depth > 0 {
        depth = depth - 1
      }
    }
  }
  let tail = cur.to_string().trim().to_owned()
  if tail != "" {
    blocks.push(tail)
  }
  // Pack adjacent small blocks up to `limit`.
  let chunks : Array[String] = []
  let acc = StringBuilder()
  for b in blocks {
    let cur_len = acc.to_string().length()
    if cur_len > 0 && cur_len + 2 + b.length() > limit {
      chunks.push(acc.to_string())
      acc.reset()
    }
    if acc.to_string().length() > 0 {
      acc.write_string("\n\n")
    }
    acc.write_string(b)
  }
  let final_chunk = acc.to_string()
  if final_chunk != "" {
    chunks.push(final_chunk)
  }
  chunks
}

///|
fn is_top_decl(trimmed : StringView) -> Bool {
  trimmed.has_prefix("fn ") ||
  trimmed.has_prefix("pub fn ") ||
  trimmed.has_prefix("struct ") ||
  trimmed.has_prefix("pub struct ") ||
  trimmed.has_prefix("enum ") ||
  trimmed.has_prefix("pub enum ") ||
  trimmed.has_prefix("def ") ||
  trimmed.has_prefix("class ") ||
  trimmed.has_prefix("func ") ||
  trimmed.has_prefix("function ") ||
  trimmed.has_prefix("export function ") ||
  trimmed.has_prefix("impl ")
}
