// A vector store in SQL over any `@moondb.AsyncDriver`, dispatched via `@moondb.DialectSpec`.
// PostgreSQL `pgvector` HNSW/IVFFlat search lives in `pgvec.mbt`; CTE RRF hybrid
// search lives in `hybrid.mbt`; filter compilation lives in `filter.mbt`.

///|
/// A `VectorStore` held in a SQL table over any `moondb` `AsyncDriver`.
pub struct SqlVectorStore[T] {
  driver : T
  embedder : &@moonrag.Embedder
  dimension : Int32
  table : String
  mut counter : Int32
}

///|
pub fn[T] SqlVectorStore::new(
  driver : T,
  embedder : &@moonrag.Embedder,
  dimension~ : Int32,
  table~ : String = "moonrag_documents",
) -> SqlVectorStore[T] raise {
  guard dimension > 0 else { raise @moonrag.Refused::Empty(what="dimension") }
  guard is_identifier(table) else {
    raise @moonrag.Refused::Malformed(at=0, why="table name")
  }
  { driver, embedder, dimension, table, counter: 0, }
}

///|
fn[T : @moondb.AsyncDriver] SqlVectorStore::table_sql(
  self : SqlVectorStore[T],
) -> String {
  quote_ident(self.driver.spec(), self.table)
}

///|
fn meta_json(document : @moonrag.Document) -> String {
  @moonjson.dumps(@json.Json::object(document.meta.copy()))
}

///|
fn stored_json(text : String, at : Int32) -> @json.Json raise {
  @moonjson.loads(text[:], flavor=@moonjson.strict) catch {
    (refused : @moonjson.Refused) =>
      raise @moonrag.Refused::Malformed(at~, why=refused.message())
  }
}

///|
fn document_of_row(row : @moondb.Row) -> @moonrag.Document raise {
  let id = row.text(0)
  let text = row.text(1)
  let meta = match row.get(2) {
    @moondb.Value::Text(text) | @moondb.Value::Json(text) =>
      match stored_json(text, 2) {
        @json.Json::Object(fields) => fields
        _ =>
          raise @moonrag.Refused::Malformed(
            at=0,
            why="metadata is not an object",
          )
      }
    other =>
      raise @moonrag.Refused::Malformed(at=2, why="metadata is " + other.kind())
  }
  @moonrag.Document::new(text, id~, meta~)
}

///|
async fn[T : @moondb.AsyncDriver] SqlVectorStore::assign_id(
  self : SqlVectorStore[T],
  document : @moonrag.Document,
) -> String {
  match document.id {
    Some(id) =>
      if id == "" {
        raise @moonrag.Refused::Empty(what="document id")
      } else {
        id
      }
    None => {
      let mut id = "doc-" + self.counter.to_string()
      self.counter = self.counter + 1
      while self.get(id) is Some(_) {
        id = "doc-" + self.counter.to_string()
        self.counter = self.counter + 1
      }
      id
    }
  }
}

///|
/// Create the table, extension, and optional pgvector index (`HNSW` or `IVFFlat`).
pub async fn[T : @moondb.AsyncDriver] SqlVectorStore::create(
  self : SqlVectorStore[T],
  pg_index~ : PgIndexKind = PgIndexKind::Hnsw(m=16, ef_construction=64),
) -> Unit {
  let spec = self.driver.spec()
  if spec.name == "postgres" {
    let _ = self.driver.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
  }
  let _ = self.driver.execute(
    create_table_sql(spec, self.table, self.dimension),
    [],
  )
  if spec.name == "postgres" && self.dimension <= 2000 {
    let _ = self.driver.execute(pgvector_index_sql(self.table, kind=pg_index), [])
  }
}

///|
pub async fn[T : @moondb.AsyncDriver] SqlVectorStore::len(
  self : SqlVectorStore[T],
) -> Int64 {
  let rows = self.driver.query("SELECT COUNT(*) FROM " + self.table_sql(), [])
  guard rows.length() == 1 else {
    raise @moonrag.Refused::Malformed(at=0, why="count returned no row")
  }
  rows[0].int64(0)
}

///|
pub async fn[T : @moondb.AsyncDriver] SqlVectorStore::clear(
  self : SqlVectorStore[T],
) -> Unit {
  let _ = self.driver.execute("DELETE FROM " + self.table_sql(), [])
}

///|
pub async fn[T : @moondb.AsyncDriver] SqlVectorStore::get(
  self : SqlVectorStore[T],
  id : String,
) -> @moonrag.Document? {
  let spec = self.driver.spec()
  let col = fn(c : String) { quote_ident(spec, c) }
  let rows = self.driver.query(
    "SELECT " +
    col("id") +
    ", " +
    col("text") +
    ", " +
    col("meta") +
    " FROM " +
    self.table_sql() +
    " WHERE " +
    col("id") +
    " = " +
    spec.placeholder(1),
    [@moondb.Value::Text(id)],
  )
  if rows.length() == 0 {
    None
  } else {
    Some(document_of_row(rows[0]))
  }
}

///|
pub impl[T : @moondb.AsyncDriver] @moonrag.VectorStore for SqlVectorStore[T] with fn add(
  self,
  documents,
) {
  let vectors = self.embedder.embed(
    documents.map(fn(document) { document.text })[:],
  )
  guard vectors.length() == documents.length() else {
    raise @moonrag.Refused::Mismatch(
      got=vectors.length(),
      want=documents.length(),
    )
  }
  for vector in vectors {
    guard vector.length() == self.dimension else {
      raise @moonrag.Refused::Mismatch(got=vector.length(), want=self.dimension)
    }
  }
  let spec = self.driver.spec()
  let sql = upsert_sql(spec, self.table, self.dimension)
  let ids : Array[String] = []
  let rows : Array[Array[@moondb.Value]] = []
  for i, document in documents {
    let id = self.assign_id(document)
    let vector = match spec.name {
      "postgres" | "mysql" => @moondb.Value::Text(vector_literal(vectors[i][:]))
      _ => @moondb.Value::Blob(encode_vector(vectors[i][:]))
    }
    rows.push([
      @moondb.Value::Text(id),
      @moondb.Value::Text(document.text),
      @moondb.Value::Text(meta_json(document)),
      vector,
    ])
    ids.push(id)
  }
  let txn = @moondb.AsyncTxn::new(self.driver)
  txn.run(async fn(txn) -> Unit raise @moondb.DbError {
    for values in rows {
      let _ = txn.driver().execute(sql, values)
    }
  })
  ids
}

///|
pub impl[T : @moondb.AsyncDriver] @moonrag.VectorStore for SqlVectorStore[T] with fn delete(
  self,
  ids,
) {
  if ids.length() == 0 {
    return
  }
  let spec = self.driver.spec()
  let placeholders : Array[String] = []
  let values : Array[@moondb.Value] = []
  for id in ids {
    values.push(@moondb.Value::Text(id))
    placeholders.push(spec.placeholder(values.length()))
  }
  let sql = "DELETE FROM " +
    self.table_sql() +
    " WHERE " +
    quote_ident(spec, "id") +
    " IN (" +
    placeholders.join(", ") +
    ")"
  let _ = self.driver.execute(sql, values)
}

///|
pub impl[T : @moondb.AsyncDriver] @moonrag.VectorStore for SqlVectorStore[T] with fn search(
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
  match self.driver.spec().name {
    "postgres" => self.search_ranked(vector, limit~, filter?)
    "mysql" => self.search_mysql(vector, limit~, filter?)
    _ => self.search_here(vector, limit~, filter?)
  }
}

///|
fn mysql_search_sql(table : String, clause : String) -> String {
  "SELECT `id`, `text`, `meta`, VECTOR_TO_STRING(`embedding`) AS `embedding` FROM " +
  table +
  clause
}

///|
async fn[T : @moondb.AsyncDriver] SqlVectorStore::search_mysql(
  self : SqlVectorStore[T],
  vector : ArrayView[Double],
  limit~ : Int32,
  filter? : @moonrag.Filter,
) -> Array[@moonrag.Scored] {
  let sql = mysql_search_sql(self.table_sql(), "")
  let hits : Array[@moonrag.Scored] = []
  for row in self.driver.query(sql, []) {
    let document = document_of_row(row)
    if filter is Some(filter) && !filter.matches(document) {
      continue
    }
    let stored = decode_vector_string(row.text(3))
    guard stored.length() == vector.length() else {
      raise @moonrag.Refused::Mismatch(
        got=stored.length(),
        want=vector.length(),
      )
    }
    hits.push({ document, score: 1.0 - @dist.cos(vector, stored[:]), })
  }
  @moonrag.rank(hits, limit)
}

///|
async fn[T : @moondb.AsyncDriver] SqlVectorStore::search_here(
  self : SqlVectorStore[T],
  vector : ArrayView[Double],
  limit~ : Int32,
  filter? : @moonrag.Filter,
) -> Array[@moonrag.Scored] {
  let sql = "SELECT \"id\", \"text\", \"meta\", \"vector\" FROM " +
    self.table_sql()
  let hits : Array[@moonrag.Scored] = []
  for row in self.driver.query(sql, []) {
    let document = document_of_row(row)
    if filter is Some(filter) && !filter.matches(document) {
      continue
    }
    let stored = decode_vector(row.blob(3)[:])
    guard stored.length() == vector.length() else {
      raise @moonrag.Refused::Mismatch(
        got=stored.length(),
        want=vector.length(),
      )
    }
    hits.push({ document, score: 1.0 - @dist.cos(vector, stored[:]), })
  }
  @moonrag.rank(hits, limit)
}

///|
pub extend SqlVectorStore with @moonrag.VectorStore::{add, delete, search}
