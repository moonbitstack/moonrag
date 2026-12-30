name = "moonbitstack/moonweavte"

version = "0.2.1"

readme = "README.md"

license = "Apache-2.0"

repository = "https://github.com/moonbitstack/moonrag"

keywords = [ "moonrag", "weavte", "vector-store", "vector-database" ]

description = "A Weaviate vector store for moonbitstack/moonrag, over its REST API."

source = "src"

preferred_target = "native"

import {
  "moonbitstack/moonrag@0.4.0",
  "moonbitstack/moonvec@0.3.0",
  "moonbitstack/moonjson@0.8.0",
  "moonbitstack/moonfetch@0.6.0",
  "moonbitstack/moonhttp@0.20.0",
  "moonbitlang/async@0.22.11",
}
