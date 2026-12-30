// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Creates a fresh in-memory property graph store backed by `moonpgq/memory`.
pub fn in_memory_store() -> @pgq_mem.Store {
  @pgq_mem.Store::new()
}

///|
/// Hybrid property-graph + vector retrieval coordinator built on `@moonpgq.Graph`.
pub struct GraphRag {
  graph : &@moonpgq.Graph
  docs : Map[String, @moonrag.Document]
}

///|
pub fn GraphRag::new(graph : &@moonpgq.Graph) -> GraphRag {
  { graph, docs: Map([]), }
}

///|
/// Registers a `Document` under `entity_id` so graph expansions can surface it
/// during `hybrid_retrieve`.
pub fn GraphRag::register_doc(
  self : GraphRag,
  entity_id : String,
  doc : @moonrag.Document,
) -> Unit {
  self.docs[entity_id] = doc
}

///|
fn value_key(v : @moonpgq.Value) -> String {
  match v {
    @moonpgq.Value::Text(s) => s
    _ => v.to_text()
  }
}

///|
/// Performs bounded breadth-first expansion from `entity_id` over outgoing and
/// incoming edges (optionally filtered by `edge_labels`), returning unique
/// `(neighbor_id, hop_distance)` pairs while guarding against graph cycles.
pub fn GraphRag::expand_entity(
  self : GraphRag,
  entity_id : String,
  hops~ : Int32 = 1,
  edge_labels~ : Array[String] = [],
) -> Array[(String, Int32)] {
  if hops <= 0 {
    return []
  }
  let visited : Map[String, Bool] = Map([])
  visited[entity_id] = true
  let queue : Array[(String, Int32)] = [(entity_id, 0)]
  let out : Array[(String, Int32)] = []
  let mut head = 0
  while head < queue.length() {
    let (cur, dist) = queue[head]
    head = head + 1
    if dist >= hops {
      continue
    }
    let cur_val = @moonpgq.Value::Text(cur)
    for e in self.graph.out_edges(cur_val, edge_labels) {
      let nb = value_key(e.in_id())
      if !visited.contains(nb) {
        visited[nb] = true
        let next_dist = dist + 1
        out.push((nb, next_dist))
        queue.push((nb, next_dist))
      }
    }
    for e in self.graph.in_edges(cur_val, edge_labels) {
      let nb = value_key(e.out_id())
      if !visited.contains(nb) {
        visited[nb] = true
        let next_dist = dist + 1
        out.push((nb, next_dist))
        queue.push((nb, next_dist))
      }
    }
  }
  out
}

///|
/// Executes a Cypher query against the underlying `@moonpgq.Graph`.
pub fn GraphRag::query_cypher(
  self : GraphRag,
  query : StringView,
  parameters~ : Array[(String, @moonpgq.Value)] = [],
) -> @cypher.Table raise @moonpgq.Refused {
  @cypher.run(self.graph, query, parameters~)
}

///|
fn doc_key(doc : @moonrag.Document, fallback : String) -> String {
  match doc.id {
    Some(id) => id
    None => fallback
  }
}

///|
/// Combines dense vector retrieval hits with multi-hop property graph
/// expansion, decaying neighbor scores by `decay^hop`, deduplicating by
/// document ID (keeping max score), and ranking up to `limit` results.
pub fn GraphRag::hybrid_retrieve(
  self : GraphRag,
  vector_hits : ArrayView[@moonrag.Scored],
  entity_key~ : String = "entity",
  hops~ : Int32 = 1,
  decay~ : Double = 0.7,
  limit~ : Int32 = 10,
) -> Array[@moonrag.Scored] {
  let best : Map[String, @moonrag.Scored] = Map([])
  fn record(k : String, scored : @moonrag.Scored) -> Unit {
    match best.get(k) {
      Some(prev) => if scored.score > prev.score { best[k] = scored }
      None => best[k] = scored
    }
  }

  for hit in vector_hits {
    let k = doc_key(hit.document, hit.document.text)
    record(k, hit)
    match hit.document.meta.get(entity_key) {
      Some(@json.Json::String(ent)) => {
        let neighbors = self.expand_entity(ent, hops~)
        for pair in neighbors {
          let (nb_id, dist) = pair
          match self.docs.get(nb_id) {
            Some(nb_doc) => {
              let factor = @math.pow(decay, dist.to_double())
              let nb_score = hit.score * factor
              let nb_key = doc_key(nb_doc, nb_id)
              record(nb_key, { document: nb_doc, score: nb_score, })
            }
            None => ()
          }
        }
      }
      _ => ()
    }
  }
  let all : Array[@moonrag.Scored] = []
  for _k, v in best {
    all.push(v)
  }
  @moonrag.rank(all, limit)
}

///|
/// Dependency-inversion bridge registering `@moonvec/index.Hnsw` as a
/// `L2 @moonpgq.ExternalIndex` without introducing upward dependencies in `moonpgq`.
pub struct HnswGraphIndex {
  index : @vec_index.Hnsw
  ids : Array[@moonpgq.Value]
}

///|
pub fn HnswGraphIndex::new(
  m~ : Int32 = 16,
  ef_construction~ : Int32 = 64,
  ef_search~ : Int32 = 32,
) -> HnswGraphIndex {
  {
    index: @vec_index.Hnsw::new(metric=Cos, m~, ef_construction~, ef_search~),
    ids: [],
  }
}

///|
/// Insert a vertex identifier paired with its embedding vector.
pub fn HnswGraphIndex::add(
  self : HnswGraphIndex,
  vertex_id : @moonpgq.Value,
  vector : Array[Double],
) -> Int32 {
  let slot = self.index.add(vector)
  if slot >= self.ids.length() {
    self.ids.push(vertex_id)
  } else {
    self.ids[slot] = vertex_id
  }
  slot
}

///|
pub impl @moonpgq.ExternalIndex for HnswGraphIndex with fn search(
  self,
  _label,
  query,
  limit,
) {
  let raw = self.index.search(query[:], limit)
  let out : Array[(@moonpgq.Value, Double)] = []
  for pair in raw {
    if pair.0 >= 0 && pair.0 < self.ids.length() {
      out.push((self.ids[pair.0], 1.0 - pair.1))
    }
  }
  out
}

///|
pub extend HnswGraphIndex with @moonpgq.ExternalIndex::{search}
