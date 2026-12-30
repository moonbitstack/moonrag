// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// PostgreSQL `pgvector` index DDL (`HNSW` / `IVFFlat`) and server-side `<=>` search.

///|
/// Index algorithm used on PostgreSQL `pgvector` embedding columns.
#derive(Eq)
pub(all) enum PgIndexKind {
  Hnsw(m~ : Int32, ef_construction~ : Int32)
  IvfFlat(lists~ : Int32)
}

///|
/// Build the `CREATE INDEX` statement for `table` using `kind`.
pub fn pgvector_index_sql(
  table : String,
  kind~ : PgIndexKind = PgIndexKind::Hnsw(m=16, ef_construction=64),
) -> String {
  match kind {
    PgIndexKind::Hnsw(m~, ef_construction~) =>
      "CREATE INDEX IF NOT EXISTS \"" +
      table +
      "_embedding_idx\" ON \"" +
      table +
      "\" USING hnsw (\"embedding\" vector_cosine_ops) WITH (m = " +
      m.to_string() +
      ", ef_construction = " +
      ef_construction.to_string() +
      ")"
    PgIndexKind::IvfFlat(lists~) =>
      "CREATE INDEX IF NOT EXISTS \"" +
      table +
      "_embedding_idx\" ON \"" +
      table +
      "\" USING ivfflat (\"embedding\" vector_cosine_ops) WITH (lists = " +
      lists.to_string() +
      ")"
  }
}

///|
/// Build the parameterized pgvector cosine-similarity `SELECT` statement.
pub fn pgvector_search_sql(
  table_sql : String,
  vector_param : String,
  clause : String,
  limit_param : String,
) -> String {
  "SELECT \"id\", \"text\", \"meta\", 1 - (\"embedding\" <=> " +
  vector_param +
  "::vector) AS \"score\" FROM " +
  table_sql +
  clause +
  " ORDER BY \"embedding\" <=> " +
  vector_param +
  "::vector, \"id\" LIMIT " +
  limit_param
}

///|
/// Server-side pgvector cosine-similarity search.
async fn[T : @moondb.AsyncDriver] SqlVectorStore::search_ranked(
  self : SqlVectorStore[T],
  vector : ArrayView[Double],
  limit~ : Int32,
  filter? : @moonrag.Filter,
) -> Array[@moonrag.Scored] {
  let binder = Binder::new(@moondb.postgres_spec)
  let at = binder.bind(@moondb.Value::Text(vector_literal(vector)))
  let clause = match filter {
    Some(filter) => " WHERE " + filter_sql(filter, binder)
    None => ""
  }
  let limit_at = binder.bind(@moondb.Value::Int(limit))
  let sql = pgvector_search_sql(self.table_sql(), at, clause, limit_at)
  let hits : Array[@moonrag.Scored] = []
  for row in self.driver.query(sql, binder.values) {
    hits.push({ document: document_of_row(row), score: row.double(3), })
  }
  hits
}
