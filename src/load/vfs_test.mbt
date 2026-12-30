// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "VfsLoader blocks path traversal and loads MemFs documents" {
  let fs = @vfs.MemFs::new()
  fs.mkdir("notes")
  fs.write("notes/a.txt", b"hello vfs")
  let loader = @load.VfsLoader::new(fs, root="notes", pattern="*.txt")
  let doc = loader.read_doc("a.txt")
  assert_eq(doc.text, "hello vfs")
  let refused = try {
    let _ = loader.resolve("../../etc/passwd")
    false
  } catch {
    @moonrag.Refused::Malformed(..) => true
    _ => false
  }
  assert_true(refused)
}
