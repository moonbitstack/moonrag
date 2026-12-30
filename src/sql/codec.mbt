// Reading and writing a vector as bytes, pgvector's text form, and `moondb` Value::Vector.

///|
/// `vector` as little-endian `f64` bytes.
fn encode_vector(vector : ArrayView[Double]) -> Bytes {
  let buffer = @buffer.Buffer::Buffer(capacity=vector.length() * 8)
  for value in vector {
    buffer.write_double_le(value)
  }
  buffer.to_bytes()
}

///|
/// The vector held in `bytes`, or `Malformed` when the length is not a whole number of `f64`s.
fn decode_vector(bytes : BytesView) -> Array[Double] raise {
  guard bytes.length() % 8 == 0 else {
    raise @moonrag.Refused::Malformed(
      at=0,
      why="vector blob is not a whole number of f64s",
    )
  }
  let out : Array[Double] = []
  let mut at = 0
  while at < bytes.length() {
    let mut bits : UInt64 = 0UL
    for i in 0..<8 {
      bits = bits | (bytes[at + i].to_uint64() << (i * 8))
    }
    out.push(bits.reinterpret_as_double())
    at = at + 8
  }
  out
}

///|
/// `vector` in pgvector's text form, `[1,2,3]`.
fn vector_literal(vector : ArrayView[Double]) -> String {
  let parts : Array[String] = []
  for value in vector {
    parts.push(value.to_string())
  }
  "[" + parts.join(",") + "]"
}

///|
/// Convert a `Double` vector into `@moondb.Value::Vector(FixedArray[Float])`.
pub fn to_vector_value(vector : ArrayView[Double]) -> @moondb.Value {
  let arr = FixedArray::makei(vector.length(), fn(i) {
    Float::from_double(vector[i])
  })
  @moondb.Value::Vector(arr)
}

///|
/// Convert a `FixedArray[Float]` vector value back into `Array[Double]`.
pub fn from_vector_value(values : FixedArray[Float]) -> Array[Double] {
  let out : Array[Double] = []
  for i = 0; i < values.length(); i = i + 1 {
    out.push(values[i].to_double())
  }
  out
}

///|
/// Read a vector back out of a `VECTOR_TO_STRING` JSON array result.
fn decode_vector_string(text : String) -> Array[Double] raise {
  match stored_json(text, 3) {
    @json.Json::Array(items) => {
      let out : Array[Double] = []
      for item in items {
        match item {
          @json.Json::Number(value, ..) => out.push(value)
          _ =>
            raise @moonrag.Refused::Malformed(
              at=3,
              why="vector entry is not a number",
            )
        }
      }
      out
    }
    _ =>
      raise @moonrag.Refused::Malformed(at=3, why="embedding is not an array")
  }
}
