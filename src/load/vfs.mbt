// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Sandboxed directory loader over `&@moonnet/vfs.Fs` and `@moonglob`.

///|
/// Loads matching UTF-8 documents from a virtual or OS filesystem under `root`,
/// guarded by `@moonglob.jail_resolve` to block path traversal (`..`).
pub struct VfsLoader {
  fs : &@vfs.Fs
  root : String
  pattern : String
}

///|
/// Construct a `VfsLoader` rooted at `root`, selecting files matching `pattern`.
pub fn VfsLoader::new(
  fs : &@vfs.Fs,
  root~ : String = ".",
  pattern~ : String = "**/*",
) -> VfsLoader {
  { fs, root, pattern, }
}

///|
/// Resolve `rel` inside `self.root` using `@moonglob.jail_resolve`.
pub fn VfsLoader::resolve(
  self : VfsLoader,
  rel : StringView,
) -> String raise @moonrag.Refused {
  @moonglob.jail_resolve(self.root[:], rel) catch {
    _ =>
      raise @moonrag.Refused::Malformed(
        at=0,
        why="unsafe path: " + rel.to_owned(),
      )
  }
}

///|
/// Collect all file paths under `self.root` matching `self.pattern`.
pub fn VfsLoader::list_matches(
  self : VfsLoader,
) -> Array[String] raise @moonrag.Refused {
  let raw = @vfs.glob(self.fs, self.root, self.pattern[:]) catch {
    _ =>
      raise @moonrag.Refused::Malformed(
        at=0,
        why="glob failed: " + self.pattern,
      )
  }
  let safe : Array[String] = []
  for path in raw {
    if @moonglob.is_safe_archive_entry(path[:]) {
      safe.push(path)
    }
  }
  safe.sort()
  safe
}

///|
/// Read a single UTF-8 file through the sandboxed `Fs` and return it as a `Document`.
pub fn VfsLoader::read_doc(
  self : VfsLoader,
  rel : StringView,
) -> @moonrag.Document raise @moonrag.Refused {
  let path = self.resolve(rel)
  let bytes = self.fs.read(path) catch {
    _ => raise @moonrag.Refused::Malformed(at=0, why="read failed: " + path)
  }
  let text = @utf8.decode(bytes[:]) catch {
    _ => raise @moonrag.Refused::Malformed(at=0, why="invalid utf-8 in " + path)
  }
  let meta : Map[String, @json.Json] = Map([
    ("source", @json.Json::string(path)),
  ])
  @moonrag.Document::new(text, id=path, meta~)
}

///|
pub impl @moonrag.Loader for VfsLoader with fn load(self) {
  let files = self.list_matches()
  let docs : Array[@moonrag.Document] = []
  for path in files {
    if self.fs.stat(path).kind is @vfs.Kind::File {
      let bytes = self.fs.read(path) catch {
        _ => raise @moonrag.Refused::Malformed(at=0, why="read failed: " + path)
      }
      let text = @utf8.decode(bytes[:]) catch {
        _ =>
          raise @moonrag.Refused::Malformed(
            at=0,
            why="invalid utf-8 in " + path,
          )
      }
      let meta : Map[String, @json.Json] = Map([
        ("source", @json.Json::string(path)),
      ])
      if path.has_suffix(".md") || path.has_suffix(".markdown") {
        let loaded = @moonrag.Loader::load(MarkdownLoader::new(path, text))
        docs.push_iter(loaded.iter())
      } else if path.has_suffix(".csv") {
        let loaded = @moonrag.Loader::load(CsvLoader::new(path, text))
        docs.push_iter(loaded.iter())
      } else if path.has_suffix(".json") {
        let loaded = @moonrag.Loader::load(JsonLoader::new(path, text))
        docs.push_iter(loaded.iter())
      } else if path.has_suffix(".html") || path.has_suffix(".htm") {
        let loaded = @moonrag.Loader::load(HtmlLoader::new(path, text))
        docs.push_iter(loaded.iter())
      } else {
        docs.push(@moonrag.Document::new(text, id=path, meta~))
      }
    }
  }
  docs
}

///|
pub extend VfsLoader with @moonrag.Loader::{load}
