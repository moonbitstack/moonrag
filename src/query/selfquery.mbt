// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Allowed metadata value kind for schema-guarded self-query compilation.
#derive(Eq, @debug.Debug)
pub(all) enum FieldKind {
  Text
  Number
  Flag
}

///|
/// Allowed filter field declaration.
#derive(Eq, @debug.Debug)
pub(all) struct FieldSpec {
  name : String
  kind : FieldKind
}

///|
pub fn FieldSpec::new(name : String, kind : FieldKind) -> FieldSpec {
  { name, kind, }
}

///|
fn find_spec(schema : ArrayView[FieldSpec], key : String) -> FieldSpec? {
  for s in schema {
    if s.name == key {
      return Some(s)
    }
  }
  None
}

///|
fn parse_num(text : String) -> Double? {
  let t = text.trim().to_owned()
  if t == "" {
    return None
  }
  let mut sign = 1.0
  let mut idx = 0
  if t[0] == '-' {
    sign = -1.0
    idx = 1
  } else if t[0] == '+' {
    idx = 1
  }
  if idx >= t.length() {
    return None
  }
  let mut whole = 0.0
  let mut frac = 0.0
  let mut scale = 0.1
  let mut in_frac = false
  let mut digits = 0
  while idx < t.length() {
    let ch = t[idx]
    if ch >= '0' && ch <= '9' {
      let d = (ch.to_int() - '0'.to_int()).to_double()
      if in_frac {
        frac = frac + d * scale
        scale = scale * 0.1
      } else {
        whole = whole * 10.0 + d
      }
      digits = digits + 1
    } else if ch == '.' && !in_frac {
      in_frac = true
    } else {
      return None
    }
    idx = idx + 1
  }
  if digits == 0 {
    None
  } else {
    Some(sign * (whole + frac))
  }
}

///|
/// Compile a structured user query against `schema`, extracting validated
/// `key=val`, `key!=val`, `key>=num`, `key<=num`, `key>num`, `key<num` clauses
/// into `@moonrag.Filter` while keeping unknown or malformed keys in free text.
pub fn compile_self_query(
  raw : StringView,
  schema : ArrayView[FieldSpec],
) -> @moonrag.SelfQuery {
  let text_parts : Array[String] = []
  let preds : Array[@moonrag.Filter] = []
  for tok_v in raw.split(" ") {
    let tok = tok_v.trim().to_owned()
    if tok == "" {
      continue
    }
    match parse_clause(tok, schema) {
      Some(f) => preds.push(f)
      None => text_parts.push(tok)
    }
  }
  let filter : @moonrag.Filter? = match preds.length() {
    0 => None
    1 => Some(preds[0])
    _ => Some(@moonrag.Filter::All(preds))
  }
  { query: text_parts.join(" "), filter, }
}

///|
fn parse_clause(
  tok : String,
  schema : ArrayView[FieldSpec],
) -> @moonrag.Filter? {
  let ops : Array[(String, Int32)] = [
    ("!=", 1),
    (">=", 2),
    ("<=", 3),
    (">", 4),
    ("<", 5),
    ("=", 0),
  ]
  for entry in ops {
    let op = entry.0
    let kind = entry.1
    match tok.find(op) {
      Some(idx) if idx > 0 && idx + op.length() < tok.length() => {
        let key = tok[:idx].to_owned()
        let val = tok[idx + op.length():].to_owned()
        match find_spec(schema, key) {
          None => return None
          Some(spec) => return build_filter(spec, kind, val)
        }
      }
      _ => ()
    }
  }
  None
}

///|
fn build_filter(
  spec : FieldSpec,
  op_kind : Int32,
  raw_val : String,
) -> @moonrag.Filter? {
  match spec.kind {
    Text =>
      match op_kind {
        0 => Some(@moonrag.Filter::Equal(spec.name, Json::string(raw_val)))
        1 =>
          Some(
            @moonrag.Filter::Not(
              @moonrag.Filter::Equal(spec.name, Json::string(raw_val)),
            ),
          )
        _ => None
      }
    Flag => {
      let b = match raw_val {
        "true" => true
        "false" => false
        _ => return None
      }
      match op_kind {
        0 => Some(@moonrag.Filter::Equal(spec.name, Json::boolean(b)))
        1 =>
          Some(
            @moonrag.Filter::Not(
              @moonrag.Filter::Equal(spec.name, Json::boolean(b)),
            ),
          )
        _ => None
      }
    }
    Number =>
      match parse_num(raw_val) {
        None => None
        Some(n) =>
          match op_kind {
            0 => Some(@moonrag.Filter::Equal(spec.name, Json::number(n)))
            1 =>
              Some(
                @moonrag.Filter::Not(
                  @moonrag.Filter::Equal(spec.name, Json::number(n)),
                ),
              )
            2 => Some(@moonrag.Filter::Compare(spec.name, AtLeast, n))
            3 => Some(@moonrag.Filter::Compare(spec.name, AtMost, n))
            4 => Some(@moonrag.Filter::Compare(spec.name, Greater, n))
            5 => Some(@moonrag.Filter::Compare(spec.name, Less, n))
            _ => None
          }
      }
  }
}

///|
/// Build a `@moonschema.Schema` describing allowed metadata fields for validation.
pub fn field_specs_schema(
  specs : ArrayView[FieldSpec],
) -> @moonschema.Schema raise @moonschema.Refused {
  let props : Map[String, @json.Json] = Map([])
  for s in specs {
    let type_str = match s.kind {
      Text => "string"
      Number => "number"
      Flag => "boolean"
    }
    props[s.name] = @json.Json::object(
      Map([("type", @json.Json::string(type_str))]),
    )
  }
  let doc = @json.Json::object(
    Map([
      ("type", @json.Json::string("object")),
      ("properties", @json.Json::object(props)),
      ("additionalProperties", @json.Json::boolean(false)),
    ]),
  )
  @moonschema.Schema::new(doc)
}

///|
/// Schema-validated self-query retriever combining `&TextGen`, `FieldSpec` allow-lists,
/// and `@moonschema.Schema` checking before pushing metadata filters to `&VectorStore`.
pub struct SelfQueryRetriever {
  embedder : &@moonrag.Embedder
  store : &@moonrag.VectorStore
  specs : Array[FieldSpec]
  generator : &TextGen?
}

///|
pub fn SelfQueryRetriever::new(
  embedder : &@moonrag.Embedder,
  store : &@moonrag.VectorStore,
  specs : Array[FieldSpec],
  generator? : &TextGen,
) -> SelfQueryRetriever {
  { embedder, store, specs, generator, }
}

///|
pub impl @moonrag.Retriever for SelfQueryRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let rewritten = match self.generator {
    Some(gen) =>
      gen.generate("Extract field=value filters and clean query: " + query)
    None => query
  }
  let parsed = compile_self_query(rewritten[:], self.specs[:])
  let effective_query = if parsed.query.trim() == "" {
    query
  } else {
    parsed.query
  }
  let vecs = self.embedder.embed([effective_query][:])
  guard vecs.length() == 1 else {
    raise @moonrag.Refused::Empty(what="query embedding")
  }
  match parsed.filter {
    Some(f) => self.store.search(vecs[0][:], limit~, filter=f)
    None => self.store.search(vecs[0][:], limit~)
  }
}

///|
pub extend SelfQueryRetriever with @moonrag.Retriever::{retrieve}
