// Pure public facade for `moonbitstack/moonrag`. All implementation lives in `spec`.

///|
pub using @spec {
  type Candidate,
  type Document,
  trait Embedder,
  type Filter,
  type GraphRagConfig,
  type HashingEmbedder,
  type InMemoryVectorStore,
  type IndexKind,
  trait Loader,
  type MmrRetriever,
  trait MultiVectorEmbedder,
  type Order,
  type ParentChildIndex,
  type Refused,
  trait Retriever,
  type Scored,
  type SearchConfig,
  type SelfQuery,
  type SimilarityRetriever,
  type SplitConfig,
  trait Splitter,
  trait VectorStore,
  parse_self_query,
  rank,
}
