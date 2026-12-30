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
async test "qdrant driver uses injected HttpTransport for CRUD and search" {
  let router = @moonfetch.MockRouter::new()
  let base = "http://qdrant.local"
  let col = base + "/collections/docs"
  router.on(@method.Method::Put, col, mock_resp(200, "{\"result\":true}"))
  router.on(
    @method.Method::Put,
    col + "/points?wait=true",
    mock_resp(200, "{\"result\":{\"status\":\"completed\"}}"),
  )
  router.on(
    @method.Method::Post,
    col + "/points/count",
    mock_resp(200, "{\"result\":{\"count\":2}}"),
  )
  router.on(
    @method.Method::Post,
    col + "/points/scroll",
    mock_resp(
      200, "{\"result\":{\"points\":[{\"id\":1,\"vector\":[1.0,0.0],\"payload\":{\"id\":\"a\",\"text\":\"alpha\",\"meta\":{\"tag\":\"x\"}}},{\"id\":2,\"vector\":[0.0,1.0],\"payload\":{\"id\":\"b\",\"text\":\"beta\",\"meta\":{\"tag\":\"y\"}}}]}}",
    ),
  )
  router.on(
    @method.Method::Post,
    col + "/points/delete?wait=true",
    mock_resp(200, "{\"result\":{\"status\":\"completed\"}}"),
  )
  let store = @moonqdrant.QdrantStore::new(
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
