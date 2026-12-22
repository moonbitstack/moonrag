// Parent-child hierarchical retrieval index: match fine-grained child chunks,
// then return their complete parent documents deduplicated in rank order.

///|
/// Maps child chunk IDs back to parent [`Document`] instances for context expansion.
pub struct ParentChildIndex {
  parents : Map[String, Document]
  child_to_parent : Map[String, String]
}

///|
/// Create an empty [`ParentChildIndex`].
pub fn ParentChildIndex::new() -> ParentChildIndex {
  { parents: Map([]), child_to_parent: Map([]), }
}

///|
/// Register a `parent` document along with its indexed child chunk IDs.
pub fn ParentChildIndex::register(
  self : ParentChildIndex,
  parent : Document,
  child_ids : ArrayView[String],
) -> Unit {
  let pid = parent.id.unwrap_or(parent.text)
  self.parents[pid] = parent
  for cid in child_ids {
    self.child_to_parent[cid] = pid
  }
}

///|
/// Expand ranked child `hits` into unique parent documents preserving highest
/// child score order up to `limit`.
pub fn ParentChildIndex::expand(
  self : ParentChildIndex,
  hits : ArrayView[Scored],
  limit~ : Int32 = 5,
) -> Array[Scored] {
  if limit <= 0 {
    return []
  }
  let seen : Map[String, Bool] = Map([])
  let out : Array[Scored] = []
  for hit in hits {
    if out.length() >= limit {
      break
    }
    let hid = hit.document.id.unwrap_or(hit.document.text)
    let pid = self.child_to_parent.get(hid).unwrap_or(hid)
    if seen.contains(pid) {
      continue
    }
    match self.parents.get(pid) {
      Some(parent) => {
        seen[pid] = true
        out.push({ document: parent, score: hit.score, })
      }
      None => {
        seen[pid] = true
        out.push(hit)
      }
    }
  }
  out
}
