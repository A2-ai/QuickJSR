# A context's memory limit. Running out must always give an R error: never a
# crash, and never a value with parts missing.
limited <- function(bytes = 2e6) {
  ctx <- JSContext$new(memory_limit = bytes)
  ctx$source(code = "var pad = []; function id(x) { return x; }
    function hoard() { const a = []; while (true) a.push(new Array(100).fill(1)); }
    function fill() {
      for (const size of [65536, 4096, 256, 8])
        try { while (true) pad.push(new ArrayBuffer(size)); } catch (e) {}
    }
    function release(n) { while (n-- > 0 && pad.length > 0) pad.length--; }")
  ctx
}

ctx <- limited()
expect_error(ctx$call("hoard"), "out of memory")
expect_error(ctx$eval("'x'.repeat(5e6)"), "out of memory")
expect_error(ctx$eval("new ArrayBuffer(5e6)"), "out of memory")
expect_equal(ctx$eval("1 + 1"), 2)

# The default is no limit
expect_equal(JSContext$new()$eval("new ArrayBuffer(5e6).byteLength"), 5e6)
expect_equal(JSContext$new(memory_limit = Inf)$eval("1 + 1"), 2)
expect_error(JSContext$new(memory_limit = 1)$eval("1 + 1"), "out of memory")

# Values from R always arrive whole, and then count towards the limit
ctx <- limited()
big <- as.double(1:5e5)
ctx$source(code = "function copy(x) { return x.slice(); }")
expect_equal(ctx$call("id", js_typed_array(big)), big)
expect_error(ctx$call("copy", js_typed_array(big)), "out of memory")
expect_equal(ctx$call("id", 1:3), 1:3)

# Convert values to and from a full context, freeing a little more each time
long <- strrep("\u00e9 ", 300)
df <- data.frame(a = 1:5, b = paste0(long, 1:5), stringsAsFactors = FALSE)
values <- list(
  long, paste0(long, 1:20), setNames(list(1, "b"), paste0(long, 1:2)), df,
  matrix(as.double(1:6), 2), js_columnar_data_frame(df), list(1, "a", NULL)
)
for (value in values) {
  free <- limited(1e8)
  want <- free$call("id", value)
  ctx <- limited()
  ctx$call("id", value)
  try(ctx$call("fill"), silent = TRUE)
  right <- wrong <- 0
  for (i in 1:60) {
    got <- tryCatch(list(ctx$call("id", value)), error = conditionMessage)
    if (is.list(got)) {
      if (identical(got[[1]], want)) right <- right + 1 else wrong <- wrong + 1
    } else if (!grepl("out of memory", got)) {
      wrong <- wrong + 1
    }
    try(ctx$call("release", i), silent = TRUE)
  }
  expect_equal(wrong, 0)
  expect_true(right > 0)
}

# A script cannot use values from R to run code that escapes the limit
ctx <- limited()
ctx$source(code = "var ran = false;
  for (const name of ['a', '0'])
    Object.defineProperty(Object.prototype, name, { set(x) { ran = true; } });")
expect_equal(ctx$call("id", list(a = 1)), list(a = 1))
expect_equal(ctx$call("id", data.frame(a = 1:2)), list(list(a = 1L), list(a = 2L)))
expect_equal(ctx$call("id", js_columnar_data_frame(data.frame(a = 1:2)))$a, 1:2)
ctx$call("id", NULL)
ctx$call("id", list(I(1), NULL))
expect_false(ctx$get("ran"))

for (bad in list(0, -1, NA_real_, "1", TRUE, c(1, 2), numeric())) {
  expect_error(
    JSContext$new(memory_limit = bad),
    "`memory_limit` must be a single positive number"
  )
}
