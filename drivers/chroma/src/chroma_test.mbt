///|
fn mock_resp(status : Int32, body : String) -> @moonfetch.Response {
  {
    status,
    reason: "",
    version: "HTTP/1.1",
    headers: [("Content-Type", "application/json")],
    url: "",
    body: @utf8.encode(body),
  }
}

///|
struct FixedEmbedder {}

///|
impl @moonrag.Embedder for FixedEmbedder with fn embed(_self, texts) {
  let out : Array[Array[Double]] = []
  for text in texts {
    if text.contains("alpha") {
      out.push([1.0, 0.0])
    } else {
      out.push([0.0, 1.0])
    }
  }
  out
}

///|
async test "chroma driver uses injected HttpTransport for v2 CRUD and search" {
  let router = @moonfetch.MockRouter::new()
  let base = "http://chroma.local"
  let cols = base +
    "/api/v2/tenants/default_tenant/databases/default_database/collections"
  let item = cols + "/uuid-1"
  router.on(@method.Method::Post, cols, mock_resp(200, "{\"id\":\"uuid-1\"}"))
  router.on(@method.Method::Post, item + "/upsert", mock_resp(200, "{}"))
  router.on(@method.Method::Get, item + "/count", mock_resp(200, "2"))
  router.on(
    @method.Method::Post,
    item + "/get",
    mock_resp(
      200, "{\"ids\":[\"a\",\"b\"],\"documents\":[\"alpha\",\"beta\"],\"metadatas\":[{\"tag\":\"x\"},{\"tag\":\"y\"}],\"embeddings\":[[1.0,0.0],[0.0,1.0]]}",
    ),
  )
  router.on(@method.Method::Post, item + "/delete", mock_resp(200, "{}"))
  let store = @moonchroma.ChromaStore::new(
    base,
    FixedEmbedder::{ },
    dimension=2,
    collection="docs",
    transport=router,
  )
  store.create()
  let ids = store.add([
    @moonrag.Document::new(
      "alpha",
      id="a",
      meta=Map([("tag", @json.Json::string("x"))]),
    ),
    @moonrag.Document::new(
      "beta",
      id="b",
      meta=Map([("tag", @json.Json::string("y"))]),
    ),
  ])
  assert_eq(ids, ["a", "b"])
  assert_eq(store.len(), 2L)
  let hits = store.search([1.0, 0.0][:], limit=2)
  assert_eq(hits.length(), 2)
  assert_eq(hits[0].document.id, Some("a"))
  let filtered = store.search(
    [1.0, 0.0][:],
    limit=2,
    filter=@moonrag.Filter::Equal("tag", @json.Json::string("y")),
  )
  assert_eq(filtered.length(), 1)
  assert_eq(filtered[0].document.id, Some("b"))
  store.delete(["a"][:])
  assert_eq(router.unmatched_count(), 0)
}
