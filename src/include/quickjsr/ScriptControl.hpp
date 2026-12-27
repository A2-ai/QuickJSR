#ifndef QUICKJSR_SCRIPTCONTROL_HPP
#define QUICKJSR_SCRIPTCONTROL_HPP

#include "quickjs.h"
#include <cpp11.hpp>
#include <exception>
#include <utility>

namespace quickjsr {
  /**
   * Keeps R errors out of QuickJS.
   *
   * R signals errors and interrupts with a long jump, and cpp11 turns those
   * into C++ exceptions. Neither may cross QuickJS's C frames, which would
   * leave the engine pointing at stack frames that no longer exist. Anything R
   * raises while a script runs is therefore held here. The script is stopped
   * with an exception that it cannot catch, and rethrow() lets R carry on once
   * QuickJS has returned.
   */
  class ScriptControl {
  public:
    // The control must outlive the context
    void attach(JSContext* ctx) { JS_SetContextOpaque(ctx, this); }

    // Null only while a context is being created
    static ScriptControl* get(JSContext* ctx) {
      return static_cast<ScriptControl*>(JS_GetContextOpaque(ctx));
    }

    // Runs the body of a native function that scripts call and that uses R.
    // Returns `failure`, with a JavaScript exception pending, if it fails.
    template <typename Result, typename Body>
    static Result call_from_script(JSContext* ctx, Result failure, Body&& body) {
      ScriptControl* control = get(ctx);
      try {
        return body();
      } catch (const cpp11::unwind_exception& e) {
        control->unwind_ = e.token;
      } catch (const std::exception& e) {
        JS_ThrowPlainError(ctx, "%s", e.what());
        return failure;
      }
      JS_ThrowInternalError(ctx, "interrupted");
      JSValue exc = JS_GetException(ctx);
      JS_SetUncatchableError(ctx, exc);
      JS_Throw(ctx, exc);
      return failure;
    }

    // Raises what R was held up in raising, if anything
    void rethrow() {
      if (unwind_) {
        throw cpp11::unwind_exception(std::exchange(unwind_, nullptr));
      }
    }

  private:
    SEXP unwind_ = nullptr;
  };
}

#endif
