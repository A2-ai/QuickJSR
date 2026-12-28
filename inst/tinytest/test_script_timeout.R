# Stopping JavaScript from R: a context's timeout, setTimeLimit(), interrupts.
# Without them, every endless loop below would hang the test suite.
spin <- "while (true) {}"
limit <- "reached its time limit of 0.1 seconds"

# --- every way of running JavaScript obeys the timeout ---
ctx <- JSContext$new(timeout = 0.1)
ctx$source(code = "function spin() { while (true) {} }")
expect_error(ctx$source(code = spin), limit)
expect_error(ctx$eval(spin), limit)
expect_error(ctx$eval_ref(spin), limit)
expect_error(ctx$call("spin"), limit)
expect_error(ctx$call_ref("spin"), limit)
expect_error(js_script_run(ctx$compile(spin)), limit)
expect_error(js_script_run_ref(ctx$compile(spin)), limit)
expect_error(js_ref_call(ctx$get_ref("spin")), limit)

file <- tempfile(fileext = ".js")
writeLines(spin, file)
expect_error(ctx$source(file = file), limit)
unlink(file)

# Property access can run JavaScript too
ctx$source(code = "globalThis.trap = {
  get loop() { while (true) {} }, set loop(x) { while (true) {} }
}")
expect_error(ctx$get("trap.loop"), limit)
expect_error(ctx$get_ref("trap.loop"), limit)
expect_error(ctx$get("trap"), limit)
expect_error(ctx$assign("trap.loop", 1), limit)
expect_error(js_ref_get(ctx$get_ref("trap"), "loop"), limit)
expect_error(js_ref_to_r(ctx$get_ref("trap")), limit)
expect_error(ctx$eval("[1, trap].map(x => x).concat([trap])"), limit)
expect_error(
  ctx$eval("new Proxy({}, { ownKeys() { while (true) {} } })"), limit
)

# --- the limit cannot be caught or outlasted by the script ---
expect_error(
  ctx$eval("while (true) { try { while (true) {} } catch (e) {} finally {} }"),
  limit
)
expect_error(ctx$eval("/(a+)+$/.test('a'.repeat(40) + 'b')"), limit)
expect_error(ctx$eval("throw { toString() { while (true) {} } }"), limit)

# R callbacks count towards the limit, and calling back in does not extend it
ctx$source(code = "function repeatedly(f) { while (true) f(); }")
expect_error(ctx$call("repeatedly", function() NULL), limit)
expect_error(ctx$call("repeatedly", function() ctx$eval("1 + 1")), limit)
expect_error(
  ctx$call("repeatedly", function() try(ctx$eval(spin), silent = TRUE)), limit
)
# Slow callbacks do not overshoot it: QuickJS itself checks only between
# thousands of steps
expect_true(system.time(
  try(ctx$call("repeatedly", function() Sys.sleep(0.02)), silent = TRUE)
)[["elapsed"]] < 2)
env <- new.env()
makeActiveBinding("slow", function() Sys.sleep(0.02), env)
ctx$source(code = "function read(env) { while (true) env.slow; }")
expect_error(ctx$call("read", env), limit)

# --- the context stays usable, and each call gets the full time ---
expect_equal(ctx$eval("1 + 1"), 2)
ctx$source(code = "function busy(ms) {
  const end = Date.now() + ms; while (Date.now() < end) {} return ms
}")
for (i in 1:4) expect_equal(ctx$call("busy", 40), 40)
expect_error(ctx$eval("null.x"), "TypeError")

# --- setTimeLimit() and interrupts stop JavaScript as they do R code ---
stopped_by_r <- function(code) {
  on.exit(setTimeLimit())
  setTimeLimit(elapsed = 0.2)
  code
}
ctx <- JSContext$new()
expect_error(stopped_by_r(ctx$eval(spin)), "elapsed time limit")
expect_error(stopped_by_r(qjs_eval(spin)), "elapsed time limit")
expect_equal(ctx$eval("1 + 1"), 2)

if (at_home() && .Platform$OS.type == "unix") {
  # The timeout only stops this test if the interrupt never arrives
  ctx <- JSContext$new(timeout = 10)
  interrupted <- function(code) {
    system(paste("(sleep 0.3; kill -INT", Sys.getpid(), ") &"))
    tryCatch(code, interrupt = function(cnd) "interrupted")
  }
  expect_equal(interrupted(ctx$eval(spin)), "interrupted")
  # An interrupt is not an error, so it also ends a loop of calls inside try()
  expect_equal(
    interrupted(repeat try(ctx$eval(spin), silent = TRUE)), "interrupted"
  )
  expect_equal(ctx$eval("1 + 1"), 2)
}

# --- arguments ---
expect_equal(JSContext$new(timeout = Inf)$eval("1 + 1"), 2)
for (bad in list(0, -1, NA_real_, "1", TRUE, c(1, 2), numeric())) {
  expect_error(JSContext$new(timeout = bad), "`timeout` must be a single positive number")
}
