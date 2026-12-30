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
async test "weaviate driver uses injected HttpTransport for CRUD and search" {
  let transport = @moonfetch.MockTransport::new(fn(req) {
    if req.url.has_suffix("/v1/schema") {
      mock_resp(200, "{}")
    } else if req.method_ == @method.Method::Delete {
      mock_resp(204, "")
    } else if req.url.has_suffix("/v1/objects") &&
      req.method_ == @method.Method::Post {
      mock_resp(200, "{}")
    } else if req.url.contains("limit=1&") || req.url.has_suffix("limit=1") {
      mock_resp(200, "{\"totalResults\":2}")
    } else if req.url.contains("include=vector") {
      mock_resp(
        200, "{\"objects\":[{\"id\":\"u1\",\"properties\":{\"docid\":\"a\",\"body\":\"alpha\",\"meta\":\"{\\\"tag\\\":\\\"x\\\"}\"},\"vector\":[1.0,0.0]},{\"id\":\"u2\",\"properties\":{\"docid\":\"b\",\"body\":\"beta\",\"meta\":\"{\\\"tag\\\":\\\"y\\\"}\"},\"vector\":[0.0,1.0]}]}",
      )
    } else {
      mock_resp(404, "{}")
    }
  })
  let store = @moonweavte.WeaviateStore::new(
    "http://weaviate.local",
    FixedEmbedder::{ },
    dimension=2,
    class_name="MoonragDoc",
    transport~,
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
}
