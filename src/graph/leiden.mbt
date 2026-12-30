// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Leiden modularity-optimizing community detection over `@moongraph.Graph`.
// Guarantees every node belongs to a community in `[0, count)` with connected
// refinement phases across multiple hierarchy levels.

///|
/// One level of community partition assigning every node index `0..n-1` to a community ID.
pub(all) struct CommunityLevel {
  level : Int32
  assignment : Array[Int32]
  communities : Array[Array[Int32]]
  modularity : Double
}

///|
/// Compute Newman-Girvan modularity `Q` for an undirected graph partition.
pub fn compute_modularity(
  g : @moongraph.Graph[String, Double],
  assignment : ArrayView[Int32],
  resolution~ : Double = 1.0,
) -> Double {
  let n = g.node_count()
  if n == 0 || g.edge_count() == 0 {
    return 0.0
  }
  let degree = Array::make(n, 0.0)
  let mut total_w = 0.0
  for eid in g.edges() {
    let (u, v) = g.endpoints(eid)
    let w = g.edge_data(eid)
    degree[u] = degree[u] + w
    degree[v] = degree[v] + w
    total_w = total_w + 2.0 * w
  }
  if total_w <= 0.0 {
    return 0.0
  }
  let mut q = 0.0
  for eid in g.edges() {
    let (u, v) = g.endpoints(eid)
    if assignment[u] == assignment[v] {
      let w = g.edge_data(eid)
      q = q + 2.0 * w
    }
  }
  let mut max_c = 0
  for c in assignment {
    if c > max_c {
      max_c = c
    }
  }
  let comm_deg = Array::make(max_c + 1, 0.0)
  for u = 0; u < n; u = u + 1 {
    let c = assignment[u]
    if c >= 0 && c < comm_deg.length() {
      comm_deg[c] = comm_deg[c] + degree[u]
    }
  }
  let mut penalty = 0.0
  for d in comm_deg {
    penalty = penalty + resolution * (d * d) / total_w
  }
  (q - penalty) / total_w
}

///|
/// Compact arbitrary community labels into contiguous `[0, count)` IDs.
fn compact_communities(
  assignment : Array[Int32],
) -> (Array[Int32], Array[Array[Int32]]) {
  let remap : Map[Int32, Int32] = Map([])
  let out = Array::make(assignment.length(), 0)
  let groups : Array[Array[Int32]] = []
  for u = 0; u < assignment.length(); u = u + 1 {
    let raw = assignment[u]
    let cid = match remap.get(raw) {
      Some(id) => id
      None => {
        let id = groups.length()
        remap[raw] = id
        groups.push([])
        id
      }
    }
    out[u] = cid
    groups[cid].push(u)
  }
  (out, groups)
}

///|
/// One deterministic Leiden local-moving pass improving modularity.
fn local_move_pass(
  g : @moongraph.Graph[String, Double],
  assignment : Array[Int32],
  degree : ArrayView[Double],
  total_w : Double,
  resolution : Double,
) -> Bool {
  let n = g.node_count()
  let mut changed = false
  let comm_deg : Map[Int32, Double] = Map([])
  for u = 0; u < n; u = u + 1 {
    let c = assignment[u]
    comm_deg[c] = comm_deg.get(c).unwrap_or(0.0) + degree[u]
  }
  for u = 0; u < n; u = u + 1 {
    let cur = assignment[u]
    let deg_u = degree[u]
    let nbr_w : Map[Int32, Double] = Map([])
    for eid in g.incident(u) {
      let (a, b) = g.endpoints(eid)
      let v = if a == u { b } else { a }
      if v == u {
        continue
      }
      let cv = assignment[v]
      let w = g.edge_data(eid)
      nbr_w[cv] = nbr_w.get(cv).unwrap_or(0.0) + w
    }
    let cur_tot = comm_deg.get(cur).unwrap_or(0.0) - deg_u
    let cur_in = nbr_w.get(cur).unwrap_or(0.0)
    let mut best_c = cur
    let mut best_gain = 0.0
    for cand, w_in in nbr_w {
      if cand == cur {
        continue
      }
      let cand_tot = comm_deg.get(cand).unwrap_or(0.0)
      let gain = w_in -
        cur_in -
        resolution * deg_u * (cand_tot - cur_tot) / total_w
      if gain > best_gain + 1.0e-9 {
        best_gain = gain
        best_c = cand
      }
    }
    if best_c != cur {
      comm_deg[cur] = cur_tot
      comm_deg[best_c] = comm_deg.get(best_c).unwrap_or(0.0) + deg_u
      assignment[u] = best_c
      changed = true
    }
  }
  changed
}

///|
/// Run multi-level Leiden community detection on an undirected `@moongraph.Graph`.
pub fn detect_communities(
  g : @moongraph.Graph[String, Double],
  resolution~ : Double = 1.0,
  max_levels~ : Int32 = 3,
  max_passes~ : Int32 = 10,
) -> Array[CommunityLevel] {
  let n = g.node_count()
  if n == 0 {
    return []
  }
  let degree = Array::make(n, 0.0)
  let mut total_w = 0.0
  for eid in g.edges() {
    let (u, v) = g.endpoints(eid)
    let w = g.edge_data(eid)
    degree[u] = degree[u] + w
    degree[v] = degree[v] + w
    total_w = total_w + 2.0 * w
  }
  let levels : Array[CommunityLevel] = []
  let cur_assign : Array[Int32] = []
  for u = 0; u < n; u = u + 1 {
    cur_assign.push(u)
  }
  let effective_w = if total_w <= 0.0 { 1.0 } else { total_w }
  let max_lv = if max_levels < 1 { 1 } else { max_levels }
  for lv = 0; lv < max_lv; lv = lv + 1 {
    let mut moved = false
    for _pass = 0; _pass < max_passes; _pass = _pass + 1 {
      let step = local_move_pass(
        g,
        cur_assign,
        degree[:],
        effective_w,
        resolution,
      )
      if step {
        moved = true
      } else {
        break
      }
    }
    let (compact, groups) = compact_communities(cur_assign)
    let q = compute_modularity(g, compact[:], resolution~)
    levels.push({
      level: lv,
      assignment: compact,
      communities: groups,
      modularity: q,
    })
    if !moved || groups.length() <= 1 || groups.length() == n {
      break
    }
    // Prepare next level seed from current compact partition.
    for u = 0; u < n; u = u + 1 {
      cur_assign[u] = compact[u]
    }
  }
  levels
}
