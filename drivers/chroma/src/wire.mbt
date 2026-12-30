// Chroma REST wire helpers and JSON decoding.

///|
fn is_identifier(name : String) -> Bool {
  if name.length() == 0 {
    return false
  }
  for i, char in name {
    let ok = if i == 0 {
      char.is_ascii_alphabetic() || char == '_'
    } else {
      char.is_ascii_alphabetic() || char.is_ascii_digit() || char == '_'
    }
    if !ok {
      return false
    }
  }
  true
}

///|
async fn call(
  transport : &@moonfetch.HttpTransport,
  verb : @method.Method,
  url : String,
  body : String,
) -> (Int32, String) {
  let req_body = if body == "" {
    @moonfetch.Body::Empty
  } else {
    @moonfetch.Body::Text(body)
  }
  let req = @moonfetch.Request::new(
    verb,
    url,
    headers=[("Content-Type", "application/json")],
    body=req_body,
  )
  let resp = transport.round_trip(req)
  (resp.status, resp.text())
}

///|
fn strings_of(value : @json.Json?) -> Array[String] {
  let out : Array[String] = []
  match value {
    Some(@json.Json::Array(items)) =>
      for item in items {
        match item {
          @json.Json::String(s) => out.push(s)
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
fn array_of(value : @json.Json?) -> Array[@json.Json] {
  match value {
    Some(@json.Json::Array(items)) => items
    _ => []
  }
}

///|
fn vector_of(value : @json.Json) -> Array[Double] {
  let out : Array[Double] = []
  match value {
    @json.Json::Array(items) =>
      for item in items {
        match item {
          @json.Json::Number(n, ..) => out.push(n)
          _ => ()
        }
      }
    _ => ()
  }
  out
}
