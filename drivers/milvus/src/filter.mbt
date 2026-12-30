// Milvus boolean filter expression compiler.

///|
/// Quote a string element for Milvus filter expressions.
fn filter_quote(id : String) -> String {
  let mut escaped = ""
  for char in id {
    if char == '"' || char == '\\' {
      escaped = escaped + "\\"
    }
    escaped = escaped + char.to_string()
  }
  "\"" + escaped + "\""
}

///|
fn id_filter(ids : ArrayView[String]) -> String {
  let parts : Array[String] = []
  for id in ids {
    parts.push(filter_quote(id))
  }
  "id in [" + parts.join(", ") + "]"
}

///|
fn json_scalar_expr(v : @json.Json) -> String {
  match v {
    @json.Json::String(s) => filter_quote(s)
    @json.Json::Number(n, ..) => n.to_string()
    @json.Json::True => "true"
    @json.Json::False => "false"
    @json.Json::Null => "null"
    _ => filter_quote(@moonjson.dumps(v))
  }
}

///|
/// Compile a `@moonrag.Filter` into a Milvus v2 boolean expression string.
pub fn filter_expr(filter : @moonrag.Filter) -> String {
  match filter {
    @moonrag.Filter::Equal(key, want) =>
      "meta[" + filter_quote(key) + "] == " + json_scalar_expr(want)
    @moonrag.Filter::OneOf(key, wants) => {
      if wants.is_empty() {
        return "false"
      }
      let parts = wants.map(json_scalar_expr)
      "meta[" + filter_quote(key) + "] in [" + parts.join(", ") + "]"
    }
    @moonrag.Filter::Exists(key) => "exists meta[" + filter_quote(key) + "]"
    @moonrag.Filter::Compare(key, order, want) => {
      let op = match order {
        @moonrag.Order::Less => "<"
        @moonrag.Order::AtMost => "<="
        @moonrag.Order::AtLeast => ">="
        @moonrag.Order::Greater => ">"
      }
      "meta[" + filter_quote(key) + "] " + op + " " + want.to_string()
    }
    @moonrag.Filter::Contains(key, want) =>
      "array_contains(meta[" +
      filter_quote(key) +
      "], " +
      json_scalar_expr(want) +
      ")"
    @moonrag.Filter::Prefix(key, prefix) =>
      "meta[" + filter_quote(key) + "] like " + filter_quote(prefix + "%")
    @moonrag.Filter::All(filters) =>
      if filters.is_empty() {
        "true"
      } else {
        "(" + filters.map(filter_expr).join(" && ") + ")"
      }
    @moonrag.Filter::Any(filters) =>
      if filters.is_empty() {
        "false"
      } else {
        "(" + filters.map(filter_expr).join(" || ") + ")"
      }
    @moonrag.Filter::Not(inner) => "!(" + filter_expr(inner) + ")"
  }
}
