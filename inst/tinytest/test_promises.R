# Results that are promises are awaited, and queued callbacks run
ctx <- JSContext$new()
expect_equal(ctx$eval("(async () => 42)()"), 42)
expect_equal(ctx$eval("(async () => { await null; return await 'done'; })()"), "done")
expect_equal(qjs_eval("Promise.all([1, Promise.resolve(2)])"), c(1, 2))
expect_error(ctx$eval("(async () => { throw new Error('lost'); })()"), "lost")
expect_error(ctx$eval("Promise.reject(new Error('lost'))"), "lost")
expect_error(ctx$eval("new Promise(() => {})"), "has not settled")

ctx$source(code = "async function twice(x) { await null; return x * 2; }")
expect_equal(ctx$call("twice", 4), 8)
expect_equal(js_script_run(ctx$compile("twice(5)")), 10)
expect_equal(js_ref_to_r(ctx$call_ref("twice", 6)), 12)
expect_equal(js_ref_to_r(js_ref_call(ctx$get_ref("twice"), 7)), 14)

# Callbacks run after a script that returns no promise, in order
ctx$source(code = "var log = ['a'];
  Promise.resolve().then(() => { log.push('c'); }); log.push('b');")
expect_equal(ctx$get("log"), c("a", "b", "c"))

# ...but not while a script is waiting for an R callback to return
ctx$source(code = "function outer(f) {
  log = []; Promise.resolve().then(() => { log.push('later'); });
  f(); log.push('first'); return 1;
}")
expect_equal(ctx$call("outer", function() ctx$eval("2")), 1)
expect_equal(ctx$get("log"), c("first", "later"))
expect_error(ctx$call("outer", function() ctx$call("twice", 1)), "has not settled")

# Errors in a module are reported
file <- tempfile(fileext = ".mjs")
writeLines("throw new Error('module failed')", file)
expect_error(ctx$source(file = file), "module failed")
writeLines("globalThis.fromModule = 3; export default 1;", file)
ctx$source(file = file)
expect_equal(ctx$get("fromModule"), 3)
unlink(file)

# An endless chain of callbacks obeys the time limit
ctx <- JSContext$new(timeout = 0.1)
expect_error(
  ctx$source(code = "function again() { Promise.resolve().then(again); } again();"),
  "time limit"
)
expect_equal(ctx$eval("1 + 1"), 2)
