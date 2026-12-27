\name{JSContext-new}
\alias{JSContext-new}
\alias{new_JSContext}
\title{Create a JavaScript context}
\usage{
new_JSContext(
  stack_size = NULL,
  profile = c("host", "standard", "bare"),
  timeout = NULL,
  memory_limit = NULL
)
}
\arguments{
  \item{stack_size}{Optional maximum JavaScript stack size in bytes.}
  \item{profile}{Context facilities to install. See Details.}
  \item{timeout}{Optional time limit in seconds for each call into the context.
  See Details.}
  \item{memory_limit}{Optional limit in bytes on the memory that the context's
  JavaScript can use. See Details.}
}
\value{A persistent \code{JSContext}.}
\description{
Creates a persistent QuickJS runtime and context.
}
\details{
Create contexts through \code{JSContext$new()}.

The \code{host} profile preserves the complete API with \code{std}, \code{os},
console helpers, and the global \code{R} bridge. The \code{standard} profile
installs \code{std}, \code{os}, and console helpers without the global
\code{R} bridge. The \code{bare} profile installs only the core JavaScript
runtime. R values can still be passed through context methods in every profile.

Running JavaScript can be interrupted from R, and obeys
\code{\link[base]{setTimeLimit}()}. A \code{timeout} stops a call with an R error,
and includes the time taken by R functions that the call uses. The context can
still be used after its JavaScript was stopped. These checks happen between
steps of a script, so one long operation inside the engine, such as sorting a
very large array, runs to its end first.

With a \code{memory_limit}, JavaScript that needs more memory fails with an R
error instead of exhausting the memory of the R process. Values passed from R
are always accepted, and then count towards the limit. An empty context uses
about 150 kB. Create a new context after running out of memory: the script's
own data may still fill the old one, and QuickJS may have failed to set up a
built-in function there.
}
\examples{
ctx <- JSContext$new(profile = "bare")
ctx$source(code = "function add(a, b) { return a + b; }")
ctx$call("add", 2, 3)

# Stop JavaScript that runs for more than a tenth of a second
ctx <- JSContext$new(timeout = 0.1)
try(ctx$eval("while (true) {}"))
}
