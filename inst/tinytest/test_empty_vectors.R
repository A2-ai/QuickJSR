# Empty vectors are empty arrays, also where vectors of one element are unboxed
empty <- list(
  numeric(0),
  integer(0),
  logical(0),
  character(0),
  factor(character(0)),
  as.Date(character(0)),
  as.POSIXct(character(0), tz = "UTC")
)

ctx <- JSContext$new()
ctx$source(
  code = "
  function json(x) { return JSON.stringify(x); }
  function fromCallback(f) { return JSON.stringify(f()); }
  function jsonAssigned() { return JSON.stringify(assigned); }
  "
)

for (x in empty) {
  expect_equal(ctx$call("json", x), "[]")
  expect_equal(ctx$call("json", list(a = x, b = 1)), '{"a":[],"b":1}')
  expect_equal(ctx$call("json", list(x, 1)), "[[],1]")
  expect_equal(ctx$call("fromCallback", function() x), "[]")
  ctx$assign("assigned", x)
  expect_equal(ctx$call("jsonAssigned"), "[]")
  expect_equal(to_json(x), "[]")
  expect_equal(to_json(x, auto_unbox = TRUE), "[]")
}

# What has one element is still a value, and NULL is still null
expect_equal(ctx$call("json", 1), "1")
expect_equal(ctx$call("json", "a"), '"a"')
expect_equal(ctx$call("json", I("a")), '["a"]')
expect_equal(ctx$call("json", c(1, 2)), "[1,2]")
expect_equal(ctx$call("json", NULL), "null")
