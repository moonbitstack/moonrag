// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "GraphRag expand_entity handles cycles, hop limits, and edge labels" {
  let store = @graph.in_memory_store()
  ignore(store.add_vertex("Entity", Some(@moonpgq.Value::Text("A"))))
  ignore(store.add_vertex("Entity", Some(@moonpgq.Value::Text("B"))))
  ignore(store.add_vertex("Entity", Some(@moonpgq.Value::Text("C"))))
  // Cycle A -> B -> C -> A plus a filtered edge A -[IGNORE]-> D
  ignore(store.add_vertex("Entity", Some(@moonpgq.Value::Text("D"))))
  ignore(
    store.add_edge(
      @moonpgq.Value::Text("A"),
      "LINKS",
      @moonpgq.Value::Text("B"),
      None,
    ),
  )
  ignore(
    store.add_edge(
      @moonpgq.Value::Text("B"),
      "LINKS",
      @moonpgq.Value::Text("C"),
      None,
    ),
  )
  ignore(
    store.add_edge(
      @moonpgq.Value::Text("C"),
      "LINKS",
      @moonpgq.Value::Text("A"),
      None,
    ),
  )
  ignore(
    store.add_edge(
      @moonpgq.Value::Text("A"),
      "IGNORE",
      @moonpgq.Value::Text("D"),
      None,
    ),
  )

  let gr = @graph.GraphRag::new(store)
  assert_eq(gr.expand_entity("A", hops=0).length(), 0)
  let hop1 = gr.expand_entity("A", hops=1, edge_labels=["LINKS"])
  assert_eq(hop1.length(), 2)
  let hop2 = gr.expand_entity("A", hops=2, edge_labels=["LINKS"])
  // Must visit B and C once each without infinite loop on A
  assert_eq(hop2.length(), 2)
}

///|
test "GraphRag hybrid_retrieve expands docs with decay and executes Cypher" {
  let store = @graph.in_memory_store()
  let va = store.add_vertex("Concept", Some(@moonpgq.Value::Text("auth")))
  let vb = store.add_vertex("Concept", Some(@moonpgq.Value::Text("jwt")))
  store.put_property(
    @moonpgq.Element::Vertex(va),
    "name",
    @moonpgq.Value::Text("Auth"),
  )
  store.put_property(
    @moonpgq.Element::Vertex(vb),
    "name",
    @moonpgq.Value::Text("JWT"),
  )
  ignore(
    store.add_edge(
      @moonpgq.Value::Text("auth"),
      "USES",
      @moonpgq.Value::Text("jwt"),
      None,
    ),
  )

  let gr = @graph.GraphRag::new(store)
  let doc_auth : @moonrag.Document = {
    id: Some("d-auth"),
    text: "Authentication overview",
    meta: Map([("entity", Json::string("auth"))]),
  }
  let doc_jwt : @moonrag.Document = {
    id: Some("d-jwt"),
    text: "JWT verification rules",
    meta: Map([("entity", Json::string("jwt"))]),
  }
  gr.register_doc("auth", doc_auth)
  gr.register_doc("jwt", doc_jwt)

  let hits : Array[@moonrag.Scored] = [{ document: doc_auth, score: 1.0, }]
  let ranked = gr.hybrid_retrieve(hits, hops=1, decay=0.8, limit=5)
  assert_eq(ranked.length(), 2)
  assert_eq(ranked[0].document.id, Some("d-auth"))
  assert_eq(ranked[1].document.id, Some("d-jwt"))
  assert_true(ranked[1].score > 0.79 && ranked[1].score < 0.81)

  let table = gr.query_cypher("MATCH (n:Concept) RETURN n.name AS name")
  assert_eq(table.rows.length(), 2)

  let mut cypher_failed = false
  ignore(gr.query_cypher("MATCH (")) catch {
    _ => cypher_failed = true
  }
  assert_true(cypher_failed)
}
