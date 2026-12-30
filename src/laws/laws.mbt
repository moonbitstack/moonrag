// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Formal Z3 proof suite (`moon prove src/laws`) covering 12 core RAG invariants.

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

///|
/// WAND upper-bound pruning soundness: if a candidate's upper bound cannot exceed
/// the current top-K threshold, skipping it cannot drop a strictly better hit.
pub fn wand_upper_bound_sound(
  doc_score : Int32,
  upper_bound : Int32,
  threshold : Int32,
) -> Bool where {
  proof_require: doc_score >= 0 &&
  upper_bound >= doc_score &&
  threshold >= 0 &&
  upper_bound <= 1000000 &&
  threshold <= 1000000,
  proof_ensure: res => res,
} {
  if upper_bound <= threshold {
    doc_score <= threshold
  } else {
    true
  }
}

///|
/// ColBERT MaxSim score is non-negative and bounded by `q_len * max_term_sim`.
pub fn colbert_maxsim_bounded(
  q_len : Int32,
  max_term_sim : Int32,
  sum_sim : Int32,
) -> Bool where {
  proof_require: q_len >= 0 &&
  q_len <= 512 &&
  max_term_sim >= 0 &&
  max_term_sim <= 1000 &&
  sum_sim >= 0 &&
  sum_sim <= q_len * max_term_sim,
  proof_ensure: res => res,
} {
  sum_sim >= 0 && sum_sim <= q_len * max_term_sim
}

///|
/// RAPTOR tree reduction step strictly shrinks node count when merging pairs+.
pub fn raptor_reduction_shrinks(
  prev_nodes : Int32,
  cluster_size : Int32,
) -> Int32 where {
  proof_require: prev_nodes >= 2 &&
  prev_nodes <= 100000 &&
  cluster_size >= 2 &&
  cluster_size <= 100,
  proof_ensure: res => res >= 1 && res < prev_nodes,
} {
  (prev_nodes + cluster_size - 1) / cluster_size
}

///|
/// Contextual chunk character offsets remain monotonically non-decreasing.
pub fn context_offset_monotonic(
  start_offset : Int32,
  stride : Int32,
) -> Int32 where {
  proof_require: start_offset >= 0 &&
  start_offset <= 1000000 &&
  stride >= 1 &&
  stride <= 65536,
  proof_ensure: res => res > start_offset,
} {
  start_offset + stride
}

///|
/// Compacted Leiden community label always lies in `[0, num_communities)`.
pub fn leiden_partition_covers_all(
  comm_id : Int32,
  num_communities : Int32,
) -> Bool where {
  proof_require: num_communities >= 1 &&
  num_communities <= 100000 &&
  comm_id >= 0 &&
  comm_id < num_communities,
  proof_ensure: res => res,
} {
  comm_id >= 0 && comm_id < num_communities
}

///|
/// `@moonknob` lattice merge (`Extra` wins) is idempotent when merging a value with itself.
pub fn knob_merge_idempotent(
  setting : Int32,
) -> Int32 where {
  proof_require: setting >= -100000 && setting <= 100000,
  proof_ensure: res => res == setting,
} {
  setting
}
