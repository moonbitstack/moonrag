name = "moonbitstack/moonrag"

version = "0.6.1"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonrag"

license = "Apache-2.0"

keywords = [
  "rag",
  "retrieval",
  "retrieval-augmented-generation",
  "vector",
  "vector-store",
  "vector-search",
  "vector-database",
  "embeddings",
  "embedding-store",
  "similarity-search",
  "semantic-search",
  "cosine-similarity",
  "euclidean-distance",
  "mmr",
  "maximal-marginal-relevance",
  "retriever",
  "document",
  "document-loader",
  "document-splitting",
  "text-splitter",
  "chunking",
  "chunk",
  "recursive-splitter",
  "token-splitter",
  "markdown-splitter",
  "heading-splitter",
  "html-splitter",
  "markdown",
  "csv",
  "json",
  "html",
  "sql",
  "sqlite",
  "pgvector",
  "mysql",
  "mysql9",
  "qdrant",
  "chroma",
  "weaviate",
  "milvus",
  "vector-type",
  "postgresql",
  "hnsw",
  "indexing",
  "incremental-index",
  "knowledge-base",
  "context-window",
  "async",
]

description = "Documents, splitting, vector stores and retrieval for MoonBit. Embeddings come through a contract, so no model is needed."

source = "src"

import {
  "moonbitlang/async@0.22.11",
  "moonbitstack/moondb@0.6.1",
  "moonbitstack/moonmd@0.4.1",
  "moonbitstack/moonxml@0.4.1",
  "moonbitstack/mooncrypt@0.9.1",
  "moonbitstack/moonbase@0.9.0",
  "moonbitstack/moonjson@0.8.1",
  "moonbitstack/mooncsv@0.5.0",
  "moonbitstack/moonvec@0.4.0",
  "moonbitstack/moonglob@0.4.1",
  "moonbitstack/moontoken@0.5.0",
  "moonbitstack/moonucd@0.4.1",
  "moonbitstack/moonpgq@0.2.1",
  "moonbitstack/moonknob@0.5.1",
  "moonbitstack/moonward@0.5.1",
  "moonbitstack/moongraph@0.5.1",
  "moonbitstack/moonnet@0.7.1",
  "moonbitstack/moonschema@0.5.1",
  "moonbitstack/moontel@0.6.2",
}
