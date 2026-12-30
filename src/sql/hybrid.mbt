// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// PostgreSQL single-SQL CTE RRF hybrid search combining `pgvector` `<=>`
// dense ANN with `tsvector`/`ts_rank_cd` full-text search.

///|
/// Build a single PostgreSQL SQL statement fusing `pgvector` cosine distance
/// and `tsvector` full-text search via Reciprocal Rank Fusion (RRF).
pub fn pg_hybrid_rrf_sql(
  table_sql : String,
  vector_param : String,
  query_param : String,
  clause : String,
  fetch_param : String,
  k_param : String,
  limit_param : String,
) -> String {
  let where_clause = if clause == "" { "" } else { " WHERE " + clause }
  let fts_where = if clause == "" {
    " WHERE to_tsvector('simple', \"text\") @@ plainto_tsquery('simple', " +
    query_param +
    ")"
  } else {
    " WHERE " +
    clause +
    " AND to_tsvector('simple', \"text\") @@ plainto_tsquery('simple', " +
    query_param +
    ")"
  }
  "WITH dense AS (" +
  "SELECT \"id\", ROW_NUMBER() OVER (ORDER BY \"embedding\" <=> " +
  vector_param +
  "::vector, \"id\") AS \"rn\" FROM " +
  table_sql +
  where_clause +
  " ORDER BY \"embedding\" <=> " +
  vector_param +
  "::vector, \"id\" LIMIT " +
  fetch_param +
  "), sparse AS (" +
  "SELECT \"id\", ROW_NUMBER() OVER (ORDER BY ts_rank_cd(to_tsvector('simple', \"text\"), plainto_tsquery('simple', " +
  query_param +
  ")) DESC, \"id\") AS \"rn\" FROM " +
  table_sql +
  fts_where +
  " ORDER BY ts_rank_cd(to_tsvector('simple', \"text\"), plainto_tsquery('simple', " +
  query_param +
  ")) DESC, \"id\" LIMIT " +
  fetch_param +
  "), fused AS (" +
  "SELECT COALESCE(d.\"id\", s.\"id\") AS \"id\", " +
  "COALESCE(1.0 / (" +
  k_param +
  " + d.\"rn\"), 0.0) + COALESCE(1.0 / (" +
  k_param +
  " + s.\"rn\"), 0.0) AS \"score\" " +
  "FROM dense d FULL OUTER JOIN sparse s ON d.\"id\" = s.\"id\"" +
  ") SELECT t.\"id\", t.\"text\", t.\"meta\", f.\"score\" " +
  "FROM fused f JOIN " +
  table_sql +
  " t ON t.\"id\" = f.\"id\" ORDER BY f.\"score\" DESC, t.\"id\" LIMIT " +
  limit_param
}

///|
/// Execute hybrid dense (`pgvector`) + lexical (`tsvector`) RRF search on PostgreSQL.
pub async fn[T : @moondb.AsyncDriver] SqlVectorStore::hybrid_search(
  self : SqlVectorStore[T],
  vector : ArrayView[Double],
  query_text : String,
  limit~ : Int32 = 10,
  fetch_limit~ : Int32 = 40,
  rrf_k~ : Double = 60.0,
  filter? : @moonrag.Filter,
) -> Array[@moonrag.Scored] {
  guard vector.length() == self.dimension else {
    raise @moonrag.Refused::Mismatch(got=vector.length(), want=self.dimension)
  }
  if limit <= 0 {
    return []
  }
  let spec = self.driver.spec()
  guard spec.name == "postgres" else {
    raise @moonrag.Refused::Unsupported(
      what="hybrid_search requires PostgreSQL with pgvector and tsvector",
    )
  }
  let binder = Binder::new(spec)
  let vec_p = binder.bind(@moondb.Value::Text(vector_literal(vector)))
  let q_p = binder.bind(@moondb.Value::Text(query_text))
  let clause = match filter {
    Some(f) => filter_sql(f, binder)
    None => ""
  }
  let fetch_p = binder.bind(@moondb.Value::Int(fetch_limit))
  let k_p = binder.bind(@moondb.Value::Double(rrf_k))
  let lim_p = binder.bind(@moondb.Value::Int(limit))
  let sql = pg_hybrid_rrf_sql(
    self.table_sql(),
    vec_p,
    q_p,
    clause,
    fetch_p,
    k_p,
    lim_p,
  )
  let hits : Array[@moonrag.Scored] = []
  for row in self.driver.query(sql, binder.values) {
    hits.push({ document: document_of_row(row), score: row.double(3), })
  }
  hits
}
