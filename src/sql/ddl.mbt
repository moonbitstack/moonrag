// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// SQL identifier validation, quoting, and cross-dialect DDL/upsert statement builders.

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
fn quote_ident(spec : @moondb.DialectSpec, name : String) -> String {
  spec.quote_ident(name)
}

///|
fn create_table_sql(
  spec : @moondb.DialectSpec,
  table : String,
  dimension : Int32,
) -> String {
  let name = quote_ident(spec, table)
  let col = fn(c : String) { quote_ident(spec, c) }
  match spec.name {
    "postgres" =>
      "CREATE TABLE IF NOT EXISTS " +
      name +
      " (" +
      col("id") +
      " TEXT PRIMARY KEY, " +
      col("text") +
      " TEXT NOT NULL, " +
      col("meta") +
      " JSONB NOT NULL, " +
      col("embedding") +
      " VECTOR(" +
      dimension.to_string() +
      ") NOT NULL)"
    "mysql" =>
      "CREATE TABLE IF NOT EXISTS " +
      name +
      " (" +
      col("id") +
      " VARCHAR(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin PRIMARY KEY, " +
      col("text") +
      " TEXT NOT NULL, " +
      col("meta") +
      " TEXT NOT NULL, " +
      col("embedding") +
      " VECTOR(" +
      dimension.to_string() +
      ") NOT NULL)"
    _ =>
      "CREATE TABLE IF NOT EXISTS " +
      name +
      " (" +
      col("id") +
      " TEXT PRIMARY KEY, " +
      col("text") +
      " TEXT NOT NULL, " +
      col("meta") +
      " TEXT NOT NULL, " +
      col("vector") +
      " BLOB NOT NULL)"
  }
}

///|
fn upsert_sql(
  spec : @moondb.DialectSpec,
  table : String,
  dimension : Int32,
) -> String {
  let name = quote_ident(spec, table)
  let col = fn(c : String) { quote_ident(spec, c) }
  let _ = dimension
  match spec.name {
    "postgres" =>
      "INSERT INTO " +
      name +
      " (" +
      col("id") +
      ", " +
      col("text") +
      ", " +
      col("meta") +
      ", " +
      col("embedding") +
      ") VALUES ($1, $2, $3::jsonb, $4::vector)" +
      " ON CONFLICT (" +
      col("id") +
      ") DO UPDATE SET " +
      col("text") +
      " = EXCLUDED." +
      col("text") +
      ", " +
      col("meta") +
      " = EXCLUDED." +
      col("meta") +
      ", " +
      col("embedding") +
      " = EXCLUDED." +
      col("embedding")
    "mysql" =>
      "INSERT INTO " +
      name +
      " (" +
      col("id") +
      ", " +
      col("text") +
      ", " +
      col("meta") +
      ", " +
      col("embedding") +
      ") VALUES (?, ?, ?, STRING_TO_VECTOR(?))" +
      " ON DUPLICATE KEY UPDATE " +
      col("text") +
      " = VALUES(" +
      col("text") +
      "), " +
      col("meta") +
      " = VALUES(" +
      col("meta") +
      "), " +
      col("embedding") +
      " = VALUES(" +
      col("embedding") +
      ")"
    _ =>
      "INSERT INTO " +
      name +
      " (" +
      col("id") +
      ", " +
      col("text") +
      ", " +
      col("meta") +
      ", " +
      col("vector") +
      ") VALUES (?, ?, ?, ?)" +
      " ON CONFLICT (" +
      col("id") +
      ") DO UPDATE SET " +
      col("text") +
      " = excluded." +
      col("text") +
      ", " +
      col("meta") +
      " = excluded." +
      col("meta") +
      ", " +
      col("vector") +
      " = excluded." +
      col("vector")
  }
}
