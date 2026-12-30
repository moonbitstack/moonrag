// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct SimpleSummarizer {}

///|
impl @graph.CommunitySummarizer for SimpleSummarizer with fn summarize(
  _self,
  level,
  entity_ids,
  _texts,
) {
  "L" + level.to_string() + ": " + entity_ids.to_owned().join(",")
}

///|
test "Leiden detects two separated cliques cleanly" {
  let g : @moongraph.Graph[String, Double] = @moongraph.Graph::new(
    directed=false,
  )
  let a = g.add_node("a")
  let b = g.add_node("b")
  let c = g.add_node("c")
  let d = g.add_node("d")
  let e = g.add_node("e")
  let f = g.add_node("f")
  ignore(g.add_edge(a, b, 2.0))
  ignore(g.add_edge(b, c, 2.0))
  ignore(g.add_edge(a, c, 2.0))
  ignore(g.add_edge(d, e, 2.0))
  ignore(g.add_edge(e, f, 2.0))
  ignore(g.add_edge(d, f, 2.0))
  ignore(g.add_edge(c, d, 0.1))
  let levels = @graph.detect_communities(g)
  assert_true(!levels.is_empty())
  let top = levels[levels.length() - 1]
  assert_eq(top.assignment[a], top.assignment[b])
  assert_eq(top.assignment[b], top.assignment[c])
  assert_eq(top.assignment[d], top.assignment[e])
  assert_eq(top.assignment[e], top.assignment[f])
  assert_true(top.assignment[a] != top.assignment[d])
  assert_true(top.modularity > 0.3)
}

///|
async test "HnswGraphIndex and LightGraphRag work end to end" {
  let hnsw = @graph.HnswGraphIndex::new()
  ignore(hnsw.add(@moonpgq.Value::Text("alpha"), [1.0, 0.0, 0.0]))
  ignore(hnsw.add(@moonpgq.Value::Text("beta"), [0.0, 1.0, 0.0]))
  let hits = @moonpgq.ExternalIndex::search(hnsw, "Entity", [1.0, 0.0, 0.0], 1)
  assert_eq(hits.length(), 1)
  assert_true(hits[0].0 == @moonpgq.Value::Text("alpha"))

  let store = @graph.in_memory_store()
  let v1 = store.add_vertex("Entity", Some(@moonpgq.Value::Text("alpha")))
  let v2 = store.add_vertex("Entity", Some(@moonpgq.Value::Text("beta")))
  ignore(store.add_edge(v1.id(), "RELATED", v2.id(), None))
  let lrag = @graph.LightGraphRag::new(store)
  lrag.register_doc(
    "alpha",
    @moonrag.Document::new("alpha graph rag", id="alpha"),
  )
  lrag.register_doc(
    "beta",
    @moonrag.Document::new("beta vector index", id="beta"),
  )
  let count = lrag.build_communities(SimpleSummarizer::{ })
  assert_true(count >= 1)
  let global = lrag.retrieve(
    "alpha",
    [],
    mode=@graph.GraphQueryMode::Global,
    limit=2,
  )
  assert_true(!global.is_empty())
}
