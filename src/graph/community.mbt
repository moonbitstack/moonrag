// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Dual-layer GraphRAG / LightRAG engine combining local entity-neighborhood
// diffusion with global Leiden community summaries.

///|
/// Produces a concise thematic summary for a community's entity descriptions.
pub(open) trait CommunitySummarizer {
  async fn summarize(
    Self,
    level : Int32,
    entity_ids : ArrayView[String],
    texts : ArrayView[String],
  ) -> String
}

///|
/// Query mode for [`LightGraphRag`].
#derive(Eq)
pub(all) enum GraphQueryMode {
  Local
  Global
  Hybrid
}

///|
/// Stored summary for one Leiden community.
pub(all) struct CommunitySummary {
  level : Int32
  community_id : Int32
  entity_ids : Array[String]
  document : @moonrag.Document
}

///|
/// Dual-layer property-graph + Leiden hierarchical community retrieval engine.
pub struct LightGraphRag {
  base : GraphRag
  summaries : Array[CommunitySummary]
  node_ids : Array[String]
  levels : Array[CommunityLevel]
}

///|
pub fn LightGraphRag::new(graph : &@moonpgq.Graph) -> LightGraphRag {
  { base: GraphRag::new(graph), summaries: [], node_ids: [], levels: [], }
}

///|
/// Register a document under `entity_id`.
pub fn LightGraphRag::register_doc(
  self : LightGraphRag,
  entity_id : String,
  doc : @moonrag.Document,
) -> Unit {
  self.base.register_doc(entity_id, doc)
}

///|
/// Project the `@moonpgq.Graph` into an undirected `@moongraph.Graph`, run
/// Leiden community detection, and summarize every discovered community.
pub async fn LightGraphRag::build_communities(
  self : LightGraphRag,
  summarizer : &CommunitySummarizer,
  resolution~ : Double = 1.0,
  max_levels~ : Int32 = 3,
) -> Int32 {
  self.summaries.clear()
  self.node_ids.clear()
  self.levels.clear()
  let proj : @moongraph.Graph[String, Double] = @moongraph.Graph::new(
    directed=false,
  )
  let id_to_idx : Map[String, Int32] = Map([])
  for v in self.base.graph.vertices() {
    let vid = value_key(v.id())
    if !id_to_idx.contains(vid) {
      let idx = proj.add_node(vid)
      id_to_idx[vid] = idx
      self.node_ids.push(vid)
    }
  }
  for e in self.base.graph.edges() {
    let out_id = value_key(e.out_id())
    let in_id = value_key(e.in_id())
    if id_to_idx.get(out_id) is Some(u) && id_to_idx.get(in_id) is Some(v) {
      ignore(proj.add_edge(u, v, 1.0))
    }
  }
  if proj.node_count() == 0 {
    return 0
  }
  let detected = detect_communities(proj, resolution~, max_levels~)
  for lv in detected {
    self.levels.push(lv)
    for cid, members in lv.communities {
      let entity_ids : Array[String] = []
      let texts : Array[String] = []
      for ni in members {
        let eid = self.node_ids[ni]
        entity_ids.push(eid)
        if self.base.docs.get(eid) is Some(doc) {
          texts.push(doc.text)
        } else {
          texts.push(eid)
        }
      }
      let summary_text = summarizer.summarize(lv.level, entity_ids[:], texts[:])
      let sid = "community-" + lv.level.to_string() + "-" + cid.to_string()
      let meta : Map[String, @json.Json] = Map([
        ("community_level", @json.Json::number(lv.level.to_double())),
        ("community_id", @json.Json::number(cid.to_double())),
      ])
      self.summaries.push({
        level: lv.level,
        community_id: cid,
        entity_ids,
        document: @moonrag.Document::new(summary_text, id=sid, meta~),
      })
    }
  }
  self.summaries.length()
}

///|
/// Number of generated community summaries across all Leiden levels.
pub fn LightGraphRag::community_count(self : LightGraphRag) -> Int32 {
  self.summaries.length()
}

///|
/// Retrieve using `Local` (entity neighborhood), `Global` (community summaries),
/// or `Hybrid` (RRF fusion of local and global layers).
pub fn LightGraphRag::retrieve(
  self : LightGraphRag,
  query : String,
  vector_hits : ArrayView[@moonrag.Scored],
  mode~ : GraphQueryMode = GraphQueryMode::Hybrid,
  hops~ : Int32 = 1,
  decay~ : Double = 0.7,
  limit~ : Int32 = 10,
) -> Array[@moonrag.Scored] {
  if limit <= 0 {
    return []
  }
  let q_lower = query.to_lower()
  let global_search = fn() -> Array[@moonrag.Scored] {
    let scored : Array[@moonrag.Scored] = []
    for cs in self.summaries {
      let text_l = cs.document.text.to_lower()
      let mut hits = 0
      let mut total = 0
      for tok_v in q_lower.split(" ") {
        let tok = tok_v.trim().to_owned()
        if tok != "" {
          total = total + 1
          if text_l.contains(tok) {
            hits = hits + 1
          }
        }
      }
      let score = if total == 0 {
        0.0
      } else {
        hits.to_double() / total.to_double()
      }
      if score > 0.0 {
        scored.push({ document: cs.document, score, })
      }
    }
    @moonrag.rank(scored, limit)
  }
  match mode {
    GraphQueryMode::Local =>
      self.base.hybrid_retrieve(vector_hits, hops~, decay~, limit~)
    GraphQueryMode::Global => global_search()
    GraphQueryMode::Hybrid => {
      let local_hits = self.base.hybrid_retrieve(
        vector_hits,
        hops~,
        decay~,
        limit~,
      )
      let global_hits = global_search()
      @moonrag.rrf_fuse([local_hits, global_hits][:], limit~)
    }
  }
}
