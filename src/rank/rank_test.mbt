// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct StaticLane {
  hits : Array[@moonrag.Scored]
}

///|
impl @moonrag.Retriever for StaticLane with fn retrieve(self, _query, limit~) {
  @moonrag.rank(self.hits, limit)
}

///|
test "rrf, weighted_fuse, ColbertScorer, and mmr_rerank rank deterministically" {
  let da = @moonrag.Document::new("alpha", id="a")
  let db = @moonrag.Document::new("beta", id="b")
  let dc = @moonrag.Document::new("gamma", id="c")

  let l1 : Array[@moonrag.Scored] = [
    { document: da, score: 0.9, },
    { document: db, score: 0.5, },
  ]
  let l2 : Array[@moonrag.Scored] = [
    { document: db, score: 10.0, },
    { document: dc, score: 2.0, },
  ]

  let fused = @rank.rrf([l1, l2][:], limit=3, k=60.0)
  assert_eq(fused[0].document.id, Some("b"))

  let wf = @rank.weighted_fuse([l1, l2][:], [0.8, 0.2][:], limit=2)
  assert_eq(wf[0].document.id, Some("a"))
  assert_true(wf[0].score > wf[1].score)
  let wf_rev = @rank.weighted_fuse([l1, l2][:], [0.1, 0.9][:], limit=2)
  assert_eq(wf_rev[0].document.id, Some("b"))
  assert_true(wf_rev[0].score > wf_rev[1].score)

  let colbert = @rank.ColbertScorer::new()
  colbert.register("a", [[1.0, 0.0], [0.0, 0.2]])
  colbert.register("b", [[1.0, 0.0], [0.0, 1.0]])
  let cb = colbert.rerank_docs([[1.0, 0.0], [0.0, 1.0]][:], l1[:], limit=2)
  assert_eq(cb[0].document.id, Some("b"))
  assert_true(cb[0].score > cb[1].score)

  let cands : Array[@moonrag.Candidate] = [
    { document: da, vector: [1.0, 0.0], },
    { document: db, vector: [0.99, 0.01], },
    { document: dc, vector: [0.5, 0.866], },
  ]
  let div = @rank.mmr_rerank([1.0, 0.0][:], cands[:], limit=2, lambda=0.3)
  assert_eq(div[0].document.id, Some("a"))
  assert_eq(div[1].document.id, Some("c"))
  let rel_only = @rank.mmr_rerank([1.0, 0.0][:], cands[:], limit=2, lambda=1.0)
  assert_eq(rel_only[1].document.id, Some("b"))
}

///|
async test "HybridRetriever fuses lanes and applies Reranker" {
  let da = @moonrag.Document::new("alpha", id="a")
  let db = @moonrag.Document::new("beta", id="b")
  let lane1 : StaticLane = {
    hits: [{ document: da, score: 0.9, }, { document: db, score: 0.4, }],
  }
  let lane2 : StaticLane = {
    hits: [{ document: db, score: 0.95, }, { document: da, score: 0.1, }],
  }
  let reranker = @rank.FnReranker::new(fn(_q, hits, lim) {
    let rev : Array[@moonrag.Scored] = []
    for h in hits {
      let bonus = if h.document.id == Some("b") { 5.0 } else { 1.0 }
      rev.push({ document: h.document, score: bonus, })
    }
    @moonrag.rank(rev, lim)
  })
  let hybrid = @rank.HybridRetriever::new([lane1, lane2], reranker~)
  let out = hybrid.retrieve("test", limit=1)
  assert_eq(out.length(), 1)
  assert_eq(out[0].document.id, Some("b"))
}
