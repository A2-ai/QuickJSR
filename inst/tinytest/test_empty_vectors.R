ctx <- JSContext$new()
ctx$source(code = "function fromCallback(f) { return JSON.stringify(f()); }")
json <- function(x) ctx$call("JSON.stringify", x)

empty <- list(
  character(0), logical(0), integer(0), numeric(0), raw(0),
  factor(character(0)), as.Date(character(0)), as.POSIXct(character(0), tz = "UTC")
)
for (x in empty) {
  expect_equal(json(x), "[]")
  expect_equal(json(list(a = x, b = 1)), '{"a":[],"b":1}')
  expect_equal(json(list(x, 1)), "[[],1]")
  expect_equal(ctx$call("fromCallback", function() x), "[]")
  ctx$assign("assigned", x)
  expect_equal(ctx$eval("JSON.stringify(assigned)"), "[]")
  expect_equal(to_json(x), "[]")
  expect_equal(to_json(x, auto_unbox = TRUE), "[]")
}

expect_equal(json(1), "1")
expect_equal(json("a"), '"a"')
expect_equal(json(I("a")), '["a"]')
expect_equal(json(c(1, 2)), "[1,2]")
expect_equal(json(NULL), "null")
