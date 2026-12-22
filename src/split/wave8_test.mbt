///|
test "CodeSplitter and SemanticSplitter preserve declarations and topic valleys" {
  let code = "pub fn a() -> Int32 {\n  1\n}\n\npub fn b() -> Int32 {\n  2\n}\n"
  let cchunks = @split.split_code(code, max_chars=25)
  assert_eq(cchunks.length(), 2)
  assert_true(cchunks[0].contains("pub fn a()"))
  assert_true(cchunks[1].contains("pub fn b()"))

  let sents = ["cats meow", "kittens purr", "matrix eigenvalues"]
  let embs = [[1.0, 0.0], [0.99, 0.1], [0.0, 1.0]]
  let schunks = @split.split_semantic(sents, embs, threshold=0.5)
  assert_eq(schunks.length(), 2)
}
