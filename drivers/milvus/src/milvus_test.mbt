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
async test "milvus driver uses injected HttpTransport for v2 CRUD and search" {
  let mut phase = 0
  let transport = @moonfetch.MockTransport::new(fn(req) {
    if req.url.has_suffix("/collections/create") ||
      req.url.has_suffix("/collections/load") ||
      req.url.has_suffix("/entities/upsert") {
      mock_resp(200, "{\"code\":0}")
    } else if req.url.has_suffix("/entities/delete") {
      phase = 1
      mock_resp(200, "{\"code\":0}")
    } else if req.url.has_suffix("/entities/query") {
      let body = req.body
      match body {
        @moonfetch.Body::Text(s) if s.contains("count(*)") =>
          mock_resp(200, "{\"data\":[{\"count(*)\":2}]}")
        _ if phase == 1 => mock_resp(200, "{\"data\":[]}")
        _ =>
          mock_resp(
            200, "{\"data\":[{\"id\":\"a\",\"text\":\"alpha\",\"meta\":\"{\\\"tag\\\":\\\"x\\\"}\",\"vector\":[1.0,0.0]},{\"id\":\"b\",\"text\":\"beta\",\"meta\":\"{\\\"tag\\\":\\\"y\\\"}\",\"vector\":[0.0,1.0]}]}",
          )
      }
    } else {
      mock_resp(404, "{}")
    }
  })
  let store = @moonmilvus.MilvusStore::new(
    "http://milvus.local",
    FixedEmbedder::{ },
    dimension=2,
    collection="docs",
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
