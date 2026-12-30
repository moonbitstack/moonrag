// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "ColbertMatrix quantizes and approximates MaxSim accurately" {
  let q = [[1.0, 0.0, 0.5], [0.0, 1.0, 0.0]]
  let d = [[1.0, 0.0, 0.5], [0.0, 0.9, 0.1]]
  let exact = @rank.max_sim(q[:], d[:])
  let qmat = @rank.ColbertMatrix::quantize(d[:])
  let approx = @rank.max_sim_quantized(q[:], qmat)
  assert_true((exact - approx).abs() < 0.05)
  let nd = qmat.to_ndarray()
  assert_eq(nd.shape(), [2, 3])
}
