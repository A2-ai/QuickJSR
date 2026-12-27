#ifndef QUICKJSR_SCRIPTCONTROL_HPP
#define QUICKJSR_SCRIPTCONTROL_HPP

#include "quickjs.h"
#include <cpp11.hpp>
#include <R_ext/Utils.h>
#include <chrono>
#include <cstddef>
#include <exception>
#include <utility>

namespace quickjsr {
  /**
   * Lets R stop running JavaScript, and limits its time and memory.
   *
   * R signals errors and interrupts with a long jump, and cpp11 turns those
   * into C++ exceptions. Neither may cross QuickJS's C frames, which would
   * leave the engine pointing at stack frames that no longer exist. Anything R
   * raises while a script runs is therefore held here. The script is stopped
   * with an exception that it cannot catch, and rethrow() lets R carry on once
   * QuickJS has returned. An interrupt therefore stays an interrupt, and try()
   * around a call does not swallow Ctrl-C.
   */
  class ScriptControl {
  public:
    // The control must outlive the context. Limits of 0 mean no limit.
    void attach(JSContext* ctx, double timeout, size_t memory_limit) {
      timeout_ = timeout;
      memory_limit_ = memory_limit;
      JS_SetContextOpaque(ctx, this);
      JS_SetInterruptHandler(JS_GetRuntime(ctx), on_interrupt, this);
      if (memory_limit > 0) JS_SetMemoryLimit(JS_GetRuntime(ctx), memory_limit);
    }

    // Null only while a context is being created
    static ScriptControl* get(JSContext* ctx) {
      return static_cast<ScriptControl*>(JS_GetContextOpaque(ctx));
    }

    bool has_memory_limit() const { return memory_limit_ > 0; }
    // Whether a script is waiting for an R callback that made this call
    bool is_nested() const { return depth_ > 1; }

    // Runs the body of a native function that scripts call and that uses R.
    // Returns `failure`, with a JavaScript exception pending, if it fails.
    template <typename Result, typename Body>
    static Result call_from_script(JSContext* ctx, Result failure, Body&& body) {
      ScriptControl* control = get(ctx);
      // QuickJS only checks between thousands of steps, by which time slow R
      // code could far exceed the time limit
      if (!control->should_stop()) {
        try {
          return body();
        } catch (const cpp11::unwind_exception& e) {
          control->unwind_ = e.token;
        } catch (const std::exception& e) {
          JS_ThrowPlainError(ctx, "%s", e.what());
          return failure;
        }
      }
      JS_ThrowInternalError(ctx, "interrupted");
      JSValue exc = JS_GetException(ctx);
      JS_SetUncatchableError(ctx, exc);
      JS_Throw(ctx, exc);
      return failure;
    }

    // Raises what R was held up in raising, or the time limit's error.
    // Returns if the script was not stopped.
    void rethrow() {
      if (unwind_) {
        throw cpp11::unwind_exception(std::exchange(unwind_, nullptr));
      }
      if (timed_out_) {
        cpp11::stop("JavaScript reached its time limit of %g seconds", timeout_);
      }
    }

  private:
    friend class ScriptScope;
    friend class UnlimitedMemory;
    using Clock = std::chrono::steady_clock;

    double timeout_ = 0;       // seconds
    size_t memory_limit_ = 0;  // bytes
    bool memory_unlimited_ = false;
    int depth_ = 0;  // calls in progress, as R callbacks can call back in
    Clock::time_point started_;
    Clock::time_point next_check_;
    bool timed_out_ = false;
    SEXP unwind_ = nullptr;

    // QuickJS calls this regularly while a script runs. The first argument is
    // the runtime in some versions of QuickJS-NG, and the context in later ones.
    template <typename Engine>
    static int on_interrupt(Engine*, void* opaque) {
      return static_cast<ScriptControl*>(opaque)->should_stop();
    }

    bool should_stop() {
      if (timed_out_ || unwind_) return true;
      const Clock::time_point now = Clock::now();
      const std::chrono::duration<double> elapsed = now - started_;
      if (timeout_ > 0 && elapsed.count() > timeout_) {
        timed_out_ = true;
        return true;
      }
      // R_CheckUserInterrupt() also runs R's event loop, so call it sparingly
      if (now < next_check_) return false;
      next_check_ = now + std::chrono::milliseconds(50);
      try {
        cpp11::unwind_protect([] { R_CheckUserInterrupt(); });
      } catch (const cpp11::unwind_exception& e) {
        unwind_ = e.token;
      }
      return unwind_ != nullptr;
    }
  };

  // Marks a call from R into JavaScript. The clock starts at the outermost
  // call, so an R callback that calls back in does not extend the time limit.
  class ScriptScope {
  public:
    explicit ScriptScope(JSContext* ctx) : control_(ScriptControl::get(ctx)) {
      if (control_->depth_++ > 0) return;
      control_->started_ = ScriptControl::Clock::now();
      control_->next_check_ =
        control_->started_ + std::chrono::milliseconds(50);
      control_->timed_out_ = false;
      control_->unwind_ = nullptr;
    }
    ~ScriptScope() { control_->depth_--; }
    ScriptScope(const ScriptScope&) = delete;
    ScriptScope& operator=(const ScriptScope&) = delete;

  private:
    ScriptControl* control_;
  };

  // Exempts values coming from R from the memory limit while they are created.
  // They still count towards it, so the script fails when it next allocates.
  // This must not surround anything that can run a script.
  class UnlimitedMemory {
  public:
    explicit UnlimitedMemory(JSContext* ctx)
      : rt_(JS_GetRuntime(ctx)), control_(ScriptControl::get(ctx)),
        active_(control_->memory_limit_ > 0 && !control_->memory_unlimited_) {
      if (!active_) return;
      control_->memory_unlimited_ = true;
      JS_SetMemoryLimit(rt_, 0);
    }
    ~UnlimitedMemory() {
      if (!active_) return;
      control_->memory_unlimited_ = false;
      JS_SetMemoryLimit(rt_, control_->memory_limit_);
    }
    UnlimitedMemory(const UnlimitedMemory&) = delete;
    UnlimitedMemory& operator=(const UnlimitedMemory&) = delete;

  private:
    JSRuntime* rt_;
    ScriptControl* control_;
    bool active_;
  };
}

#endif
