# R functions passed into JS: reference handling, GC preservation, and error
# propagation across the C boundary.
jsc <- JSContext$new()

# Regression for js_fun_static: invoking one R callback several times within a
# single JS call previously released a borrowed reference and segfaulted once
# the callback was called more than twice.
jsc$source(
  code = "function applyN(f, n) { var s = 0; for (var i = 0; i < n; i++) s += f(i); return s; }"
)
expect_equal(jsc$call("applyN", function(x) x, 5L), sum(0:4))
expect_equal(jsc$call("applyN", function(x) x * 2, 20L), sum((0:19) * 2))
jsc$source(code = "function callThree(f) { return f(1, 2, 3); }")
expect_equal(jsc$call("callThree", function(x, y, z) x + y * 10 + z * 100), 321)

# Closures/captures still resolve
mult <- 10
expect_equal(jsc$call("applyN", function(x) x * mult, 4L), sum((0:3) * 10))

# Regression for the missing R_PreserveObject: an R function stored in a JS
# global with no remaining R reference must survive garbage collection.
jsc$source(code = "function useStored() { return storedFn(7); }")
jsc$assign("storedFn", function(x) x + 1)
gc()
gc()
expect_equal(jsc$call("useStored"), 8)

# Many distinct stored callbacks, each capturing its own value, survive gc
for (k in 1:20) {
  local({
    kk <- k
    jsc$assign(paste0("fn", kk), function() kk * 100)
  })
}
gc()
gc()
jsc$source(code = "function callFn(name) { return globalThis[name](); }")
expect_equal(jsc$call("callFn", "fn7"), 700)
expect_equal(jsc$call("callFn", "fn20"), 2000)

# An error raised inside an R callback must surface as an R error rather than
# unwinding through the QuickJS C stack.
jsc$source(code = "function callf(f) { return f(); }")
expect_error(jsc$call("callf", function() stop("boom")), "boom")

# The engine remains usable after a trapped callback error
expect_equal(jsc$call("applyN", function(x) x, 3L), 3)

# Regression for errors raised while converting a callback's arguments or its
# result. They unwound through the QuickJS C stack, so the engine kept a stale
# frame and a later JavaScript error crashed R.
survives <- function(pattern, code) {
  expect_error(code, pattern)
  for (i in 1:20) try(jsc$source(code = "null.x"), silent = TRUE)
  expect_equal(jsc$call("applyN", function(x) x, 3L), 3)
}
jsc$source(code = "const bad = { get a() { throw new Error('bad getter'); } };
  function passBad(f) { try { return f(bad); } catch (e) { return 'caught'; } }
  function setBad(env) { env.x = bad; }
  function getValue(env) { return env.value; }")
env <- new.env()
env$value <- 1i
survives("bad getter", jsc$call("passBad", function(x) 1))
survives("type complex", jsc$call("callf", function() 1i))
survives("bad getter", jsc$call("setBad", env))
survives("type complex", jsc$call("getValue", env))

# An error that cannot be turned into text is still an R error
expect_error(
  jsc$source(code = "throw { toString() { throw new Error('no text'); } }"),
  "error message unavailable"
)
