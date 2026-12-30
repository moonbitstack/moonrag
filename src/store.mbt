// The in-memory store: the reference implementation of `VectorStore`, backed by
// `@moonvec/index` (`Flat`, `Hnsw`, or `IvfPq`). Metadata filters are applied via
// `search_filtered` so filtered searches never pay for documents they will drop.

///|
/// Selects the underlying `@moonvec/index` structure for [`InMemoryVectorStore`].
#derive(Eq, Debug)
pub(all) enum IndexKind {
  Flat
  Hnsw(m~ : Int32, ef_construction~ : Int32, ef_search~ : Int32)
  IvfPq
}

///|
/// Internal wrapper over `@moonvec/index` implementations.
enum BackendIndex {
  Flat(@vec_index.Flat)
  Hnsw(@vec_index.Hnsw)
  IvfPq(@vec_index.IvfPq?)
}

///|
fn BackendIndex::of_kind(kind : IndexKind) -> BackendIndex {
  match kind {
    IndexKind::Flat => BackendIndex::Flat(@vec_index.Flat::new(metric=Cos))
    IndexKind::Hnsw(m~, ef_construction~, ef_search~) =>
      BackendIndex::Hnsw(
        @vec_index.Hnsw::new(metric=Cos, m~, ef_construction~, ef_search~),
      )
    IndexKind::IvfPq => BackendIndex::IvfPq(None)
  }
}

///|
fn BackendIndex::add(self : BackendIndex, vec : Array[Double]) -> Int32 {
  match self {
    BackendIndex::Flat(idx) => idx.add(vec)
    BackendIndex::Hnsw(idx) => idx.add(vec)
    BackendIndex::IvfPq(Some(idx)) => idx.add(vec)
    BackendIndex::IvfPq(None) => -1
  }
}

///|
fn BackendIndex::remove(self : BackendIndex, slot : Int32) -> Unit {
  if slot < 0 {
    return
  }
  match self {
    BackendIndex::Flat(idx) => ignore(idx.remove(slot))
    BackendIndex::Hnsw(idx) => ignore(idx.remove(slot))
    BackendIndex::IvfPq(Some(idx)) => ignore(idx.remove(slot))
    BackendIndex::IvfPq(None) => ()
  }
}

///|
fn BackendIndex::search_filtered(
  self : BackendIndex,
  query : ArrayView[Double],
  k : Int32,
  pred : (Int32) -> Bool,
) -> Array[(Int32, Double)] {
  match self {
    BackendIndex::Flat(idx) => idx.search_filtered(query, k, pred)
    BackendIndex::Hnsw(idx) => idx.search_filtered(query, k, pred)
    BackendIndex::IvfPq(Some(idx)) => idx.search_filtered(query, k, pred)
    BackendIndex::IvfPq(None) => []
  }
}

///|
fn BackendIndex::encode(self : BackendIndex) -> Bytes {
  match self {
    BackendIndex::Flat(idx) => idx.encode()
    BackendIndex::Hnsw(idx) => idx.encode()
    BackendIndex::IvfPq(Some(idx)) => idx.encode()
    BackendIndex::IvfPq(None) => b""
  }
}

///|
/// A `VectorStore` held in memory, keyed by document id, indexed via `@moonvec/index`.
pub struct InMemoryVectorStore {
  embedder : &Embedder
  kind : IndexKind
  mut entries : Array[(String, Document, Array[Double])]
  slot_of : Map[String, Int32]
  entry_of_slot : Map[Int32, Int32]
  mut index : BackendIndex
  mut counter : Int32
}

///|
/// An empty store that embeds with `embedder` and indexes with exact `Flat` cosine search.
pub fn InMemoryVectorStore::new(embedder : &Embedder) -> InMemoryVectorStore {
  InMemoryVectorStore::with_index(embedder, kind=IndexKind::Flat)
}

///|
/// An empty store using the chosen `@moonvec/index` backend (`Flat`, `Hnsw`, or `IvfPq`).
pub fn InMemoryVectorStore::with_index(
  embedder : &Embedder,
  kind~ : IndexKind = IndexKind::Flat,
) -> InMemoryVectorStore {
  {
    embedder,
    kind,
    entries: [],
    slot_of: Map([]),
    entry_of_slot: Map([]),
    index: BackendIndex::of_kind(kind),
    counter: 0,
  }
}

///|
/// Encode the underlying `@moonvec/index` into bytes for offline Wasm snapshots.
pub fn InMemoryVectorStore::encode_index(self : InMemoryVectorStore) -> Bytes {
  self.index.encode()
}

///|
/// Decode a previously encoded `Hnsw` snapshot into this store.
pub fn InMemoryVectorStore::load_hnsw(
  self : InMemoryVectorStore,
  bytes : Bytes,
) -> Bool {
  match @vec_index.Hnsw::decode(bytes) {
    Some(hnsw) => {
      self.index = BackendIndex::Hnsw(hnsw)
      true
    }
    None => false
  }
}

///|
/// Rebuild the `@moonvec/index` cleanly from `self.entries`.
fn InMemoryVectorStore::rebuild_index(self : InMemoryVectorStore) -> Unit {
  self.slot_of.clear()
  self.entry_of_slot.clear()
  match self.kind {
    IndexKind::IvfPq =>
      if self.entries.length() >= 8 {
        let vecs = self.entries.map(fn(e) { e.2 })
        let idx = @vec_index.IvfPq::build(vecs, metric=Cos)
        self.index = BackendIndex::IvfPq(Some(idx))
        for i, entry in self.entries {
          self.slot_of[entry.0] = i
          self.entry_of_slot[i] = i
        }
      } else {
        let idx = @vec_index.Flat::new(metric=Cos)
        self.index = BackendIndex::Flat(idx)
        for i, entry in self.entries {
          let slot = self.index.add(entry.2)
          self.slot_of[entry.0] = slot
          self.entry_of_slot[slot] = i
        }
      }
    other => {
      self.index = BackendIndex::of_kind(other)
      for i, entry in self.entries {
        let slot = self.index.add(entry.2)
        self.slot_of[entry.0] = slot
        self.entry_of_slot[slot] = i
      }
    }
  }
}

///|
fn InMemoryVectorStore::assign_id(
  self : InMemoryVectorStore,
  document : Document,
) -> String raise {
  match document.id {
    Some(id) => if id == "" { raise Empty(what="document id") } else { id }
    None => {
      let mut id = "doc-" + self.counter.to_string()
      self.counter = self.counter + 1
      while self.contains(id) {
        id = "doc-" + self.counter.to_string()
        self.counter = self.counter + 1
      }
      id
    }
  }
}

///|
/// Store documents that already carry their vectors, returning their ids.
pub fn InMemoryVectorStore::add_vectors(
  self : InMemoryVectorStore,
  documents : Array[Document],
  vectors : ArrayView[Array[Double]],
) -> Array[String] raise {
  guard documents.length() == vectors.length() else {
    raise Mismatch(got=vectors.length(), want=documents.length())
  }
  for i, vector in vectors {
    if i > 0 && vector.length() != vectors[0].length() {
      raise Mismatch(got=vector.length(), want=vectors[0].length())
    }
  }
  let mut needs_rebuild = false
  let ids : Array[String] = []
  for i, document in documents {
    let id = self.assign_id(document)
    if self.contains(id) {
      self.remove(id)
      needs_rebuild = true
    }
    let idx_pos = self.entries.length()
    self.entries.push((id, document, vectors[i]))
    match self.kind {
      IndexKind::IvfPq => needs_rebuild = true
      _ =>
        if !needs_rebuild {
          let slot = self.index.add(vectors[i])
          self.slot_of[id] = slot
          self.entry_of_slot[slot] = idx_pos
        }
    }
    ids.push(id)
  }
  if needs_rebuild {
    self.rebuild_index()
  }
  ids
}

///|
fn InMemoryVectorStore::contains(
  self : InMemoryVectorStore,
  id : String,
) -> Bool {
  self.slot_of.contains(id) ||
  self.entries.iter().any(fn(entry) { entry.0 == id })
}

///|
fn InMemoryVectorStore::remove(self : InMemoryVectorStore, id : String) -> Unit {
  if self.slot_of.get(id) is Some(slot) {
    self.index.remove(slot)
    self.slot_of.remove(id)
    self.entry_of_slot.remove(slot)
  }
  let kept : Array[(String, Document, Array[Double])] = []
  for entry in self.entries {
    if entry.0 != id {
      kept.push(entry)
    }
  }
  if kept.length() != self.entries.length() {
    self.entries = kept
    self.rebuild_index()
  }
}

///|
/// The number of stored documents.
pub fn InMemoryVectorStore::len(self : InMemoryVectorStore) -> Int32 {
  self.entries.length()
}

///|
/// The ids of the stored documents, in the order they were added.
pub fn InMemoryVectorStore::ids(self : InMemoryVectorStore) -> Array[String] {
  self.entries.map(fn(entry) { entry.0 })
}

///|
/// The document stored under `id`, or `None`.
pub fn InMemoryVectorStore::get(
  self : InMemoryVectorStore,
  id : String,
) -> Document? {
  for entry in self.entries {
    if entry.0 == id {
      return Some({ ..entry.1, id: Some(entry.0), })
    }
  }
  None
}

///|
/// The vector stored for `id`, or `None`.
pub fn InMemoryVectorStore::vector_of(
  self : InMemoryVectorStore,
  id : String,
) -> Array[Double]? {
  for entry in self.entries {
    if entry.0 == id {
      return Some(entry.2)
    }
  }
  None
}

///|
/// Remove every stored document.
pub fn InMemoryVectorStore::clear(self : InMemoryVectorStore) -> Unit {
  self.entries = []
  self.slot_of.clear()
  self.entry_of_slot.clear()
  self.index = BackendIndex::of_kind(self.kind)
  self.counter = 0
}

///|
pub impl VectorStore for InMemoryVectorStore with fn add(self, documents) {
  let vectors = self.embedder.embed(
    documents.map(fn(document) { document.text })[:],
  )
  guard vectors.length() == documents.length() else {
    raise Mismatch(got=vectors.length(), want=documents.length())
  }
  self.add_vectors(documents, vectors[:])
}

///|
pub impl VectorStore for InMemoryVectorStore with fn delete(self, ids) {
  for id in ids {
    self.remove(id)
  }
}

///|
/// Hits carry the id each document is stored under, filtered and queried via `@moonvec/index`.
pub impl VectorStore for InMemoryVectorStore with fn search(
  self,
  vector,
  limit~,
  filter?,
) {
  if limit <= 0 || self.entries.length() == 0 {
    return []
  }
  let dim = self.entries[0].2.length()
  guard vector.length() == dim else {
    raise Mismatch(got=vector.length(), want=dim)
  }
  let pred = fn(slot : Int32) -> Bool {
    match self.entry_of_slot.get(slot) {
      Some(pos) =>
        match filter {
          Some(f) => f.matches(self.entries[pos].1)
          None => true
        }
      None => false
    }
  }
  let raw = self.index.search_filtered(vector, limit, pred)
  let hits : Array[Scored] = []
  for pair in raw {
    match self.entry_of_slot.get(pair.0) {
      Some(pos) => {
        let entry = self.entries[pos]
        let score = cosine_similarity(vector, entry.2[:])
        hits.push({ document: { ..entry.1, id: Some(entry.0), }, score, })
      }
      None => ()
    }
  }
  rank(hits, limit)
}

///|
pub extend InMemoryVectorStore with VectorStore::{add, delete, search}
