// Metadata filters as parameterized SQL over `@moondb.DialectSpec`.

///|
/// A statement under construction: the values bound so far and the dialect spec spelling placeholders.
priv struct Binder {
  spec : @moondb.DialectSpec
  values : Array[@moondb.Value]
}

///|
fn Binder::new(spec : @moondb.DialectSpec) -> Binder {
  { spec, values: [], }
}

///|
/// Bind `value`, returning the placeholder that refers to it.
fn Binder::bind(self : Binder, value : @moondb.Value) -> String {
  self.values.push(value)
  self.spec.placeholder(self.values.length())
}

///|
fn meta_column() -> String {
  "\"meta\""
}

///|
/// `filter` as a `WHERE` clause body, binding every value into `binder`.
fn filter_sql(filter : @moonrag.Filter, binder : Binder) -> String raise {
  match filter {
    @moonrag.Filter::Equal(key, want) => {
      let at = binder.bind(@moondb.Value::Text(key))
      let value = binder.bind(@moondb.Value::Json(@moonjson.dumps(want)))
      "(" + meta_column() + " -> " + at + ") = " + value + "::jsonb"
    }
    @moonrag.Filter::OneOf(key, wants) => {
      if wants.length() == 0 {
        return "FALSE"
      }
      let at = binder.bind(@moondb.Value::Text(key))
      let parts : Array[String] = []
      for want in wants {
        let value = binder.bind(@moondb.Value::Json(@moonjson.dumps(want)))
        parts.push(value + "::jsonb")
      }
      "(" + meta_column() + " -> " + at + ") IN (" + parts.join(", ") + ")"
    }
    @moonrag.Filter::Exists(key) => {
      let at = binder.bind(@moondb.Value::Text(key))
      "jsonb_exists(" + meta_column() + ", " + at + ")"
    }
    @moonrag.Filter::Compare(key, order, want) => {
      let at = binder.bind(@moondb.Value::Text(key))
      let value = binder.bind(@moondb.Value::Double(want))
      let operator = match order {
        @moonrag.Order::Less => "<"
        @moonrag.Order::AtMost => "<="
        @moonrag.Order::AtLeast => ">="
        @moonrag.Order::Greater => ">"
      }
      "(jsonb_typeof(" +
      meta_column() +
      " -> " +
      at +
      ") = 'number' AND (" +
      meta_column() +
      " ->> " +
      at +
      ")::numeric " +
      operator +
      " " +
      value +
      ")"
    }
    @moonrag.Filter::Contains(key, want) => {
      let at = binder.bind(@moondb.Value::Text(key))
      match want {
        @json.Json::String(sub) => {
          let sub_p = binder.bind(@moondb.Value::Text("%" + sub + "%"))
          let arr_p = binder.bind(
            @moondb.Value::Json(@moonjson.dumps(@json.Json::array([want]))),
          )
          "((jsonb_typeof(" +
          meta_column() +
          " -> " +
          at +
          ") = 'string' AND (" +
          meta_column() +
          " ->> " +
          at +
          ") LIKE " +
          sub_p +
          ") OR (jsonb_typeof(" +
          meta_column() +
          " -> " +
          at +
          ") = 'array' AND (" +
          meta_column() +
          " -> " +
          at +
          ") @> " +
          arr_p +
          "::jsonb))"
        }
        _ => {
          let arr_p = binder.bind(
            @moondb.Value::Json(@moonjson.dumps(@json.Json::array([want]))),
          )
          "(jsonb_typeof(" +
          meta_column() +
          " -> " +
          at +
          ") = 'array' AND (" +
          meta_column() +
          " -> " +
          at +
          ") @> " +
          arr_p +
          "::jsonb)"
        }
      }
    }
    @moonrag.Filter::Prefix(key, prefix) => {
      let at = binder.bind(@moondb.Value::Text(key))
      let pat = binder.bind(@moondb.Value::Text(prefix + "%"))
      "(jsonb_typeof(" +
      meta_column() +
      " -> " +
      at +
      ") = 'string' AND (" +
      meta_column() +
      " ->> " +
      at +
      ") LIKE " +
      pat +
      ")"
    }
    @moonrag.Filter::All(filters) =>
      join_filters(filters, " AND ", "TRUE", binder)
    @moonrag.Filter::Any(filters) =>
      join_filters(filters, " OR ", "FALSE", binder)
    @moonrag.Filter::Not(inner) => "(NOT " + filter_sql(inner, binder) + ")"
  }
}

///|
fn join_filters(
  filters : Array[@moonrag.Filter],
  operator : String,
  empty : String,
  binder : Binder,
) -> String raise {
  if filters.length() == 0 {
    return empty
  }
  let parts : Array[String] = []
  for filter in filters {
    parts.push(filter_sql(filter, binder))
  }
  "(" + parts.join(operator) + ")"
}
