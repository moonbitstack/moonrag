// A `VectorStore` held in a Milvus collection, over Milvus's v2 REST API.
// Wire encoding lives in `wire.mbt`; filter compilation lives in `filter.mbt`.

///|
pub struct MilvusStore {
  base : String
  collection : String
  embedder : &@moonrag.Embedder
  dimension : Int32
  transport : &@moonfetch.HttpTransport
  mut counter : Int32
}

///|
/// A store over the Milvus server at `base` (for example `http://127.0.0.1:19530`).
pub fn MilvusStore::new(
  base : String,
  embedder : &@moonrag.Embedder,
  dimension~ : Int32,
  collection~ : String = "moonrag_documents",
  transport? : &@moonfetch.HttpTransport,
) -> MilvusStore raise {
  guard dimension > 0 else { raise @moonrag.Refused::Empty(what="dimension") }
  guard is_identifier(collection) else {
    raise @moonrag.Refused::Malformed(at=0, why="collection name")
  }
  let http : &@moonfetch.HttpTransport = match transport {
    Some(t) => t
    None => @moonfetch.Client::new()
  }
  { base, collection, embedder, dimension, transport: http, counter: 0, }
}

///|
fn MilvusStore::assign_id(
  self : MilvusStore,
  document : @moonrag.Document,
) -> String raise {
  match document.id {
    Some(id) =>
      if id == "" {
        raise @moonrag.Refused::Empty(what="document id")
      } else {
        id
      }
    None => {
      let id = "doc-" + self.counter.to_string()
      self.counter = self.counter + 1
      id
    }
  }
}

///|
async fn MilvusStore::rows_with(
  self : MilvusStore,
  filter : String,
  fields : Array[@json.Json],
) -> Array[MilvusRow] {
  let body = @json.Json::object(
      Map([
        ("collectionName", @json.Json::string(self.collection)),
        ("filter", @json.Json::string(filter)),
        ("outputFields", @json.Json::array(fields)),
        ("limit", @json.Json::number(10000.0)),
        ("consistencyLevel", @json.Json::string("Strong")),
      ]),
    )
    |> @moonjson.dumps
  let (code, text) = call(
    self.transport,
    @method.Method::Post,
    self.base + "/v2/vectordb/entities/query",
    body,
  )
  guard code >= 200 && code < 300 else {
    raise @moonrag.Refused::Malformed(
      at=0,
      why="milvus query: " + code.to_string(),
    )
  }
  rows_of(text)
}

///|
async fn MilvusStore::ids_where(
  self : MilvusStore,
  filter : String,
) -> Array[String] {
  let ids : Array[String] = []
  for row in self.rows_with(filter, [@json.Json::string("id")]) {
    ids.push(row.id)
  }
  ids
}

///|
/// Create the collection (tolerating one that already exists) and load it for querying.
pub async fn MilvusStore::create(self : MilvusStore) -> Unit {
  let body = collection_create_body(self.collection, self.dimension)
  let _ = call(
    self.transport,
    @method.Method::Post,
    self.base + "/v2/vectordb/collections/create",
    body,
  )
  let load = @json.Json::object(
      Map([("collectionName", @json.Json::string(self.collection))]),
    )
    |> @moonjson.dumps
  let (code, text) = call(
    self.transport,
    @method.Method::Post,
    self.base + "/v2/vectordb/collections/load",
    load,
  )
  guard code >= 200 && code < 300 else {
    raise @moonrag.Refused::Malformed(
      at=0,
      why="milvus load: " + code.to_string() + " " + text,
    )
  }
}

///|
/// Remove every stored row, leaving the collection.
pub async fn MilvusStore::clear(self : MilvusStore) -> Unit {
  let ids = self.ids_where("")
  if ids.length() > 0 {
    self.delete_rows(ids)
  }
}

///|
async fn MilvusStore::all_rows(self : MilvusStore) -> Array[MilvusRow] {
  self.rows_with("", [
    @json.Json::string("id"),
    @json.Json::string("text"),
    @json.Json::string("meta"),
    @json.Json::string("vector"),
  ])
}

///|
/// The number of stored rows.
pub async fn MilvusStore::len(self : MilvusStore) -> Int64 {
  let body = @json.Json::object(
      Map([
        ("collectionName", @json.Json::string(self.collection)),
        ("filter", @json.Json::string("")),
        ("outputFields", @json.Json::array([@json.Json::string("count(*)")])),
        ("consistencyLevel", @json.Json::string("Strong")),
      ]),
    )
    |> @moonjson.dumps
  let (code, text) = call(
    self.transport,
    @method.Method::Post,
    self.base + "/v2/vectordb/entities/query",
    body,
  )
  guard code >= 200 && code < 300 else {
    raise @moonrag.Refused::Malformed(
      at=0,
      why="milvus count: " + code.to_string(),
    )
  }
  match @moonjson.loads(text[:], flavor=@moonjson.strict) {
    @json.Json::Object(fields) =>
      match fields.get("data") {
        Some(@json.Json::Array(items)) =>
          match items.get(0) {
            Some(@json.Json::Object(row)) =>
              match row.get("count(*)") {
                Some(@json.Json::Number(n, ..)) => n.to_int64()
                _ => 0L
              }
            _ => 0L
          }
        _ => 0L
      }
    _ => 0L
  }
}

///|
async fn MilvusStore::delete_rows(
  self : MilvusStore,
  ids : Array[String],
) -> Unit {
  if ids.length() == 0 {
    return
  }
  let body = @json.Json::object(
      Map([
        ("collectionName", @json.Json::string(self.collection)),
        ("filter", @json.Json::string(id_filter(ids[:]))),
      ]),
    )
    |> @moonjson.dumps
  let _ = call(
    self.transport,
    @method.Method::Post,
    self.base + "/v2/vectordb/entities/delete",
    body,
  )
  for i = 0; i < 100; i = i + 1 {
    if self.ids_where(id_filter(ids[:])).length() == 0 {
      return
    }
    @async.sleep(50)
  }
}

///|
async fn MilvusStore::await_upserted(
  self : MilvusStore,
  ids : Array[String],
  texts : Array[String],
) -> Unit {
  for iter = 0; iter < 200; iter = iter + 1 {
    let rows = self.rows_with(id_filter(ids[:]), [
      @json.Json::string("id"),
      @json.Json::string("text"),
    ])
    if rows.length() == ids.length() {
      let mut ok = true
      for row in rows {
        let mut found = false
        for j, id in ids {
          if id == row.id {
            found = true
            if texts[j] != row.text {
              ok = false
            }
          }
        }
        if !found {
          ok = false
        }
      }
      if ok {
        return
      }
    }
    @async.sleep(50)
  }
}

///|
/// Embed `documents`, upsert them, and return the ids they are stored under.
pub impl @moonrag.VectorStore for MilvusStore with fn add(self, documents) {
  let vectors = self.embedder.embed(
    documents.map(fn(document) { document.text })[:],
  )
  guard vectors.length() == documents.length() else {
    raise @moonrag.Refused::Mismatch(
      got=vectors.length(),
      want=documents.length(),
    )
  }
  let data : Array[@json.Json] = []
  let returned : Array[String] = []
  let texts : Array[String] = []
  for i, document in documents {
    guard vectors[i].length() == self.dimension else {
      raise @moonrag.Refused::Mismatch(
        got=vectors[i].length(),
        want=self.dimension,
      )
    }
    let id = self.assign_id(document)
    returned.push(id)
    texts.push(document.text)
    let coordinates : Array[@json.Json] = []
    for x in vectors[i] {
      coordinates.push(@json.Json::number(x))
    }
    data.push(
      @json.Json::object(
        Map([
          ("id", @json.Json::string(id)),
          ("vector", @json.Json::array(coordinates)),
          ("text", @json.Json::string(document.text)),
          (
            "meta",
            @json.Json::string(
              @json.Json::object(document.meta.copy()) |> @moonjson.dumps,
            ),
          ),
        ]),
      ),
    )
  }
  let body = @json.Json::object(
      Map([
        ("collectionName", @json.Json::string(self.collection)),
        ("data", @json.Json::array(data)),
      ]),
    )
    |> @moonjson.dumps
  let (code, text) = call(
    self.transport,
    @method.Method::Post,
    self.base + "/v2/vectordb/entities/upsert",
    body,
  )
  guard code >= 200 && code < 300 else {
    raise @moonrag.Refused::Malformed(
      at=0,
      why="milvus upsert: " + code.to_string() + " " + text,
    )
  }
  self.await_upserted(returned, texts)
  returned
}

///|
/// Delete the rows stored under `ids`. An id not present is not an error.
pub impl @moonrag.VectorStore for MilvusStore with fn delete(self, ids) {
  let owned : Array[String] = []
  for id in ids {
    owned.push(id)
  }
  self.delete_rows(owned)
}

///|
/// The best `limit` documents for `vector`, best first.
pub impl @moonrag.VectorStore for MilvusStore with fn search(
  self,
  vector,
  limit~,
  filter?,
) {
  guard vector.length() == self.dimension else {
    raise @moonrag.Refused::Mismatch(got=vector.length(), want=self.dimension)
  }
  if limit <= 0 {
    return []
  }
  let hits : Array[@moonrag.Scored] = []
  for row in self.all_rows() {
    let document = @moonrag.Document::new(row.text, id=row.id, meta=row.meta)
    if filter is Some(f) && !f.matches(document) {
      continue
    }
    guard row.vector.length() == vector.length() else {
      raise @moonrag.Refused::Mismatch(
        got=row.vector.length(),
        want=vector.length(),
      )
    }
    hits.push({ document, score: 1.0 - @dist.cos(vector, row.vector[:]), })
  }
  @moonrag.rank(hits, limit)
}

///|
pub extend MilvusStore with @moonrag.VectorStore::{add, delete, search}
