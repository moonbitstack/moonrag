// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Configuration knobs following `@moonknob`'s `Preset < Config < Flat` lattice.

///|
/// Configuration for document splitting.
#derive(Eq, Debug)
pub(all) struct SplitConfig {
  chunk_size : Int32
  chunk_overlap : Int32
  keep_separator : Bool
}

///|
pub fn SplitConfig::preset() -> SplitConfig {
  { chunk_size: 1000, chunk_overlap: 200, keep_separator: false, }
}

///|
#callsite(autofill(loc))
pub fn SplitConfig::resolve(
  config? : SplitConfig,
  chunk_size? : Int32,
  chunk_overlap? : Int32,
  keep_separator? : Bool,
  wins? : @moonknob.Wins,
  loc~ : SourceLoc,
) -> SplitConfig {
  let _ = loc
  let base = config.unwrap_or(SplitConfig::preset())
  let m = @moonknob.Merge::new(wins.unwrap_or(@moonknob.Wins::Extra))
  {
    chunk_size: m.pick("chunk_size", base.chunk_size, chunk_size),
    chunk_overlap: m.pick("chunk_overlap", base.chunk_overlap, chunk_overlap),
    keep_separator: m.pick(
      "keep_separator",
      base.keep_separator,
      keep_separator,
    ),
  }
}

///|
pub impl @moonknob.Mergeable for SplitConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  {
    chunk_size: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "chunk_size"),
      self.chunk_size,
      Some(other.chunk_size),
    ),
    chunk_overlap: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "chunk_overlap"),
      self.chunk_overlap,
      Some(other.chunk_overlap),
    ),
    keep_separator: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "keep_separator"),
      self.keep_separator,
      Some(other.keep_separator),
    ),
  }
}

///|
/// Configuration for vector and hybrid retrieval.
#derive(Eq, Debug)
pub(all) struct SearchConfig {
  limit : Int32
  fetch_limit : Int32
  rrf_k : Double
  lambda : Double
}

///|
pub fn SearchConfig::preset() -> SearchConfig {
  { limit: 5, fetch_limit: 20, rrf_k: 60.0, lambda: 0.5, }
}

///|
#callsite(autofill(loc))
pub fn SearchConfig::resolve(
  config? : SearchConfig,
  limit? : Int32,
  fetch_limit? : Int32,
  rrf_k? : Double,
  lambda? : Double,
  wins? : @moonknob.Wins,
  loc~ : SourceLoc,
) -> SearchConfig {
  let _ = loc
  let base = config.unwrap_or(SearchConfig::preset())
  let m = @moonknob.Merge::new(wins.unwrap_or(@moonknob.Wins::Extra))
  {
    limit: m.pick("limit", base.limit, limit),
    fetch_limit: m.pick("fetch_limit", base.fetch_limit, fetch_limit),
    rrf_k: m.pick("rrf_k", base.rrf_k, rrf_k),
    lambda: m.pick("lambda", base.lambda, lambda),
  }
}

///|
pub impl @moonknob.Mergeable for SearchConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  {
    limit: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "limit"),
      self.limit,
      Some(other.limit),
    ),
    fetch_limit: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "fetch_limit"),
      self.fetch_limit,
      Some(other.fetch_limit),
    ),
    rrf_k: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "rrf_k"),
      self.rrf_k,
      Some(other.rrf_k),
    ),
    lambda: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "lambda"),
      self.lambda,
      Some(other.lambda),
    ),
  }
}

///|
/// Configuration for property-graph and community GraphRAG retrieval.
#derive(Eq, Debug)
pub(all) struct GraphRagConfig {
  hops : Int32
  decay : Double
  limit : Int32
  resolution : Double
  max_levels : Int32
}

///|
pub fn GraphRagConfig::preset() -> GraphRagConfig {
  { hops: 1, decay: 0.7, limit: 10, resolution: 1.0, max_levels: 3, }
}

///|
#callsite(autofill(loc))
pub fn GraphRagConfig::resolve(
  config? : GraphRagConfig,
  hops? : Int32,
  decay? : Double,
  limit? : Int32,
  resolution? : Double,
  max_levels? : Int32,
  wins? : @moonknob.Wins,
  loc~ : SourceLoc,
) -> GraphRagConfig {
  let _ = loc
  let base = config.unwrap_or(GraphRagConfig::preset())
  let m = @moonknob.Merge::new(wins.unwrap_or(@moonknob.Wins::Extra))
  {
    hops: m.pick("hops", base.hops, hops),
    decay: m.pick("decay", base.decay, decay),
    limit: m.pick("limit", base.limit, limit),
    resolution: m.pick("resolution", base.resolution, resolution),
    max_levels: m.pick("max_levels", base.max_levels, max_levels),
  }
}

///|
pub impl @moonknob.Mergeable for GraphRagConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  {
    hops: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "hops"),
      self.hops,
      Some(other.hops),
    ),
    decay: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "decay"),
      self.decay,
      Some(other.decay),
    ),
    limit: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "limit"),
      self.limit,
      Some(other.limit),
    ),
    resolution: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "resolution"),
      self.resolution,
      Some(other.resolution),
    ),
    max_levels: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "max_levels"),
      self.max_levels,
      Some(other.max_levels),
    ),
  }
}
