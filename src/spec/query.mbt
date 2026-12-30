// Schema-guarded self-query filter extraction: parses `key=value` filter
// predicates only when `key` appears in an explicit allow-list.

///|
/// Parsed self-query result: cleaned semantic query plus optional safe filter.
pub(all) struct SelfQuery {
  query : String
  filter : Filter?
}

///|
/// Extract `key=value` tokens matching `allowed_fields` into a conjunction
/// [`Filter`]; unknown keys stay in the free-text semantic query so untrusted
/// prompts cannot invent metadata columns.
pub fn parse_self_query(
  raw : StringView,
  allowed_fields : ArrayView[String],
) -> SelfQuery {
  let text_parts : Array[String] = []
  let preds : Array[Filter] = []
  for tok_v in raw.split(" ") {
    let tok = tok_v.trim().to_owned()
    if tok == "" {
      continue
    }
    match tok.find("=") {
      Some(eq_idx) if eq_idx > 0 && eq_idx + 1 < tok.length() => {
        let k = tok[:eq_idx].to_owned()
        let v = tok[eq_idx + 1:].to_owned()
        if allowed_fields.contains(k) {
          preds.push(Filter::Equal(k, Json::string(v)))
        } else {
          text_parts.push(tok)
        }
      }
      _ => text_parts.push(tok)
    }
  }
  let filter : Filter? = match preds.length() {
    0 => None
    1 => Some(preds[0])
    _ => Some(Filter::All(preds))
  }
  { query: text_parts.join(" "), filter, }
}
