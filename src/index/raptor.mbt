// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// RAPTOR (Recursive Abstractive Processing for Tree-Organized Retrieval).
// Builds a multi-level summary tree bottom-up over chunk embeddings and supports
// both collapsed-tree and top-down beam tree-traversal retrieval.

///|
/// Abstraction contract producing a summary for a cluster of documents.
pub(open) trait RaptorSummarizer {
  async fn summarize(Self, texts : ArrayView[String]) -> String
}

///|
/// Search mode for [`RaptorIndex`].
#derive(Eq, Debug)
pub(all) enum RaptorMode {
  CollapsedTree
  TreeTraversal(beam_width~ : Int32)
}

///|
/// One node in the RAPTOR hierarchy.
#derive(Debug)
pub(all) struct RaptorNode {
  id : String
  level : Int32
  document : @moonrag.Document
  vector : Array[Double]
  children : Array[Int32]
}

///|
/// Multi-level recursive abstractive tree index.
pub struct RaptorIndex {
  embedder : &@moonrag.Embedder
  summarizer : &RaptorSummarizer
  nodes : Array[RaptorNode]
  levels : Array[Array[Int32]]
  cluster_size : Int32
  max_levels : Int32
}

///|
pub fn RaptorIndex::new(
  embedder : &@moonrag.Embedder,
  summarizer : &RaptorSummarizer,
  cluster_size~ : Int32 = 4,
  max_levels~ : Int32 = 3,
) -> RaptorIndex {
  let csize = if cluster_size < 2 { 2 } else { cluster_size }
  let mlev = if max_levels < 1 { 1 } else { max_levels }
  {
    embedder,
    summarizer,
    nodes: [],
    levels: [],
    cluster_size: csize,
    max_levels: mlev,
  }
}

///|
/// Number of nodes across all tree levels.
pub fn RaptorIndex::node_count(self : RaptorIndex) -> Int32 {
  self.nodes.length()
}

///|
/// Number of levels built (level 0 is leaves).
pub fn RaptorIndex::height(self : RaptorIndex) -> Int32 {
  self.levels.length()
}

///|
/// Build the recursive tree from leaf `documents`.
pub async fn RaptorIndex::build(
  self : RaptorIndex,
  documents : Array[@moonrag.Document],
) -> Unit {
  self.nodes.clear()
  self.levels.clear()
  if documents.is_empty() {
    return
  }
  let leaf_vecs = self.embedder.embed(documents.map(fn(d) { d.text })[:])
  let level0 : Array[Int32] = []
  for i, doc in documents {
    let idx = self.nodes.length()
    let id = doc.id.unwrap_or("raptor-0-" + i.to_string())
    self.nodes.push({
      id,
      level: 0,
      document: { ..doc, id: Some(id), },
      vector: leaf_vecs[i],
      children: [],
    })
    level0.push(idx)
  }
  self.levels.push(level0)
  let mut cur_level = 0
  while cur_level + 1 < self.max_levels && self.levels[cur_level].length() > 1 {
    let prev = self.levels[cur_level]
    let groups = cluster_greedy(prev[:], self.nodes[:], self.cluster_size)
    if groups.length() >= prev.length() {
      break
    }
    let next_level : Array[Int32] = []
    let summary_texts : Array[String] = []
    for g in groups {
      let texts = g.map(fn(ni) { self.nodes[ni].document.text })
      summary_texts.push(self.summarizer.summarize(texts[:]))
    }
    let summary_vecs = self.embedder.embed(summary_texts[:])
    for gi, g in groups {
      let idx = self.nodes.length()
      let lv = cur_level + 1
      let id = "raptor-" + lv.to_string() + "-" + gi.to_string()
      let meta : Map[String, @json.Json] = Map([
        (
          "raptor_level",
          @json.Json::number(lv.to_double(), repr=lv.to_string()),
        ),
      ])
      let doc = @moonrag.Document::new(summary_texts[gi], id~, meta~)
      self.nodes.push({
        id,
        level: lv,
        document: doc,
        vector: summary_vecs[gi],
        children: g,
      })
      next_level.push(idx)
    }
    self.levels.push(next_level)
    cur_level = cur_level + 1
  }
}

///|
/// Greedy cosine-similarity clustering capped at `cluster_size` items per cluster.
fn cluster_greedy(
  node_ids : ArrayView[Int32],
  nodes : ArrayView[RaptorNode],
  cluster_size : Int32,
) -> Array[Array[Int32]] {
  let assigned = Array::make(node_ids.length(), false)
  let groups : Array[Array[Int32]] = []
  for i = 0; i < node_ids.length(); i = i + 1 {
    if assigned[i] {
      continue
    }
    assigned[i] = true
    let seed = node_ids[i]
    let group : Array[Int32] = [seed]
    while group.length() < cluster_size {
      let mut best_j = -1
      let mut best_sim = -2.0
      for j = i + 1; j < node_ids.length(); j = j + 1 {
        if assigned[j] {
          continue
        }
        let sim = if nodes[seed].vector.length() ==
          nodes[node_ids[j]].vector.length() {
          1.0 - @dist.cos(nodes[seed].vector[:], nodes[node_ids[j]].vector[:])
        } else {
          0.0
        }
        if sim > best_sim {
          best_sim = sim
          best_j = j
        }
      }
      if best_j < 0 {
        break
      }
      assigned[best_j] = true
      group.push(node_ids[best_j])
    }
    groups.push(group)
  }
  groups
}

///|
/// Search the RAPTOR tree using `mode` (`CollapsedTree` or `TreeTraversal`).
pub fn RaptorIndex::search(
  self : RaptorIndex,
  query_vec : ArrayView[Double],
  limit~ : Int32 = 5,
  mode~ : RaptorMode = RaptorMode::CollapsedTree,
) -> Array[@moonrag.Scored] {
  if limit <= 0 || self.nodes.is_empty() {
    return []
  }
  match mode {
    RaptorMode::CollapsedTree => {
      let hits : Array[@moonrag.Scored] = []
      for node in self.nodes {
        let score = if query_vec.length() == node.vector.length() {
          1.0 - @dist.cos(query_vec, node.vector[:])
        } else {
          0.0
        }
        hits.push({ document: node.document, score, })
      }
      @moonrag.rank(hits, limit)
    }
    RaptorMode::TreeTraversal(beam_width~) => {
      let bw = if beam_width < 1 { 1 } else { beam_width }
      let collected : Array[@moonrag.Scored] = []
      let mut frontier = self.levels[self.levels.length() - 1].copy()
      while !frontier.is_empty() {
        let scored_ids : Array[(Double, Int32)] = []
        for ni in frontier {
          let s = if query_vec.length() == self.nodes[ni].vector.length() {
            1.0 - @dist.cos(query_vec, self.nodes[ni].vector[:])
          } else {
            0.0
          }
          scored_ids.push((s, ni))
          collected.push({ document: self.nodes[ni].document, score: s, })
        }
        scored_ids.sort_by(fn(a, b) { b.0.compare(a.0) })
        let next_frontier : Array[Int32] = []
        let take = if bw < scored_ids.length() {
          bw
        } else {
          scored_ids.length()
        }
        for i = 0; i < take; i = i + 1 {
          let ni = scored_ids[i].1
          next_frontier.push_iter(self.nodes[ni].children.iter())
        }
        frontier = next_frontier
      }
      @moonrag.rank(collected, limit)
    }
  }
}

///|
/// Retriever adapter around [`RaptorIndex`].
pub struct RaptorRetriever {
  index : RaptorIndex
  mode : RaptorMode
}

///|
pub fn RaptorRetriever::new(
  index : RaptorIndex,
  mode~ : RaptorMode = RaptorMode::CollapsedTree,
) -> RaptorRetriever {
  { index, mode, }
}

///|
pub impl @moonrag.Retriever for RaptorRetriever with fn retrieve(
  self,
  query,
  limit~,
) {
  let vecs = self.index.embedder.embed([query][:])
  guard vecs.length() == 1 else {
    raise @moonrag.Refused::Empty(what="query embedding")
  }
  self.index.search(vecs[0][:], limit~, mode=self.mode)
}

///|
pub extend RaptorRetriever with @moonrag.Retriever::{retrieve}
