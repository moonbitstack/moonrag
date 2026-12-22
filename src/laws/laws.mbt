// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub fn chunk_stride_positive(
  chunk_size : Int32,
  chunk_overlap : Int32,
) -> Int32 where {
  proof_require: chunk_size > 0 &&
  chunk_overlap >= 0 &&
  chunk_overlap < chunk_size &&
  chunk_size <= 65536,
  proof_ensure: res => res >= 1 && res <= chunk_size,
} {
  chunk_size - chunk_overlap
}

///|
pub fn top_k_bounded_by_corpus(
  k : Int32,
  corpus_len : Int32,
) -> Int32 where {
  proof_require: k >= 0 &&
  corpus_len >= 0 &&
  k <= 1000000 &&
  corpus_len <= 1000000,
  proof_ensure: res => res >= 0 && res <= corpus_len && res <= k,
} {
  if k < corpus_len {
    k
  } else {
    corpus_len
  }
}

///|
pub fn mmr_lambda_complement(
  lambda_pct : Int32,
) -> Int32 where {
  proof_require: lambda_pct >= 0 && lambda_pct <= 100,
  proof_ensure: res => res == 100,
} {
  let div_pct = 100 - lambda_pct
  lambda_pct + div_pct
}

///|
pub fn incremental_index_count_non_negative(
  existing : Int32,
  added : Int32,
  removed : Int32,
) -> Int32 where {
  proof_require: existing >= 0 &&
  added >= 0 &&
  removed >= 0 &&
  removed <= existing &&
  existing <= 1000000 &&
  added <= 1000000,
  proof_ensure: res => res >= 0,
} {
  existing - removed + added
}

///|
pub fn rrf_rank_denom_positive(
  k : Int32,
  rank_idx : Int32,
) -> Int32 where {
  proof_require: k >= 1 && k <= 10000 && rank_idx >= 0 && rank_idx <= 100000,
  proof_ensure: res => res >= 2,
} {
  k + rank_idx + 1
}

///|
pub fn bm25_tf_count_non_negative(
  tf : Int32,
  doc_len : Int32,
) -> Bool where {
  proof_require: tf >= 0 && doc_len >= 0 && tf <= doc_len && doc_len <= 1000000,
  proof_ensure: res => res,
} {
  tf >= 0 && tf <= doc_len
}
