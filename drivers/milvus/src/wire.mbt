// Milvus REST wire helpers and row decoding.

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
/// One row Milvus returns: its id, document text, metadata and vector.
priv struct MilvusRow {
  id : String
  text : String
  meta : Map[String, @json.Json]
  vector : Array[Double]
}

///|
/// The rows in `data` of a query response, decoded.
fn rows_of(body : String) -> Array[MilvusRow] raise {
  let out : Array[MilvusRow] = []
  let root = match @moonjson.loads(body[:], flavor=@moonjson.strict) {
    @json.Json::Object(fields) => fields
    _ => Map([])
  }
  let data = match root.get("data") {
    Some(@json.Json::Array(items)) => items
    _ => []
  }
  for item in data {
    let row = match item {
      @json.Json::Object(fields) => fields
      _ => Map([])
    }
    let id = match row.get("id") {
      Some(@json.Json::String(s)) => s
      _ => ""
    }
    let text = match row.get("text") {
      Some(@json.Json::String(s)) => s
      _ => ""
    }
    let meta = match row.get("meta") {
      Some(@json.Json::String(raw)) =>
        match @moonjson.loads(raw[:], flavor=@moonjson.strict) {
          @json.Json::Object(fields) => fields
          _ => Map([])
        }
      _ => Map([])
    }
    let vector : Array[Double] = []
    match row.get("vector") {
      Some(@json.Json::Array(items)) =>
        for v in items {
          match v {
            @json.Json::Number(n, ..) => vector.push(n)
            _ => ()
          }
        }
      _ => ()
    }
    if id != "" {
      out.push({ id, text, meta, vector, })
    }
  }
  out
}

///|
fn collection_create_body(collection : String, dimension : Int32) -> String {
  @json.Json::object(
    Map([
      ("collectionName", @json.Json::string(collection)),
      (
        "schema",
        @json.Json::object(
          Map([
            ("autoId", @json.Json::boolean(false)),
            (
              "fields",
              @json.Json::array([
                @json.Json::object(
                  Map([
                    ("fieldName", @json.Json::string("id")),
                    ("dataType", @json.Json::string("VarChar")),
                    ("isPrimary", @json.Json::boolean(true)),
                    (
                      "elementTypeParams",
                      @json.Json::object(
                        Map([("max_length", @json.Json::number(65535.0))]),
                      ),
                    ),
                  ]),
                ),
                @json.Json::object(
                  Map([
                    ("fieldName", @json.Json::string("vector")),
                    ("dataType", @json.Json::string("FloatVector")),
                    (
                      "elementTypeParams",
                      @json.Json::object(
                        Map([("dim", @json.Json::number(dimension.to_double()))]),
                      ),
                    ),
                  ]),
                ),
                @json.Json::object(
                  Map([
                    ("fieldName", @json.Json::string("text")),
                    ("dataType", @json.Json::string("VarChar")),
                    (
                      "elementTypeParams",
                      @json.Json::object(
                        Map([("max_length", @json.Json::number(65535.0))]),
                      ),
                    ),
                  ]),
                ),
                @json.Json::object(
                  Map([
                    ("fieldName", @json.Json::string("meta")),
                    ("dataType", @json.Json::string("VarChar")),
                    (
                      "elementTypeParams",
                      @json.Json::object(
                        Map([("max_length", @json.Json::number(65535.0))]),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
      (
        "indexParams",
        @json.Json::array([
          @json.Json::object(
            Map([
              ("metricType", @json.Json::string("COSINE")),
              ("fieldName", @json.Json::string("vector")),
              ("indexName", @json.Json::string("vector")),
              (
                "params",
                @json.Json::object(
                  Map([("index_type", @json.Json::string("AUTOINDEX"))]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ]),
  )
  |> @moonjson.dumps
}
