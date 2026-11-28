# Design

## Context

The interpreter currently delegates property and call behavior to overridable methods. Indexing and iteration also have dynamic access paths, and default type resolution can call the target runtime. The host policy must cover the operation before any of those paths execute.

## Decisions

- Expose a single callback for host operations. It receives the operation and operands and supplies the result or throws. Restricted evaluation keeps named script functions separate from host bindings and dispatches its own functions directly. Host code can call an exported script function through the interpreter. JavaScript recognizes interpreter-created functions and ranges through weak identity lookups.
- Use typed iteration for interpreter-created ranges so dead-code elimination retains the iterator methods. The host supplies other iterators when a policy is installed. The interpreter meters acquisition and each host iterator step.
- Check work at expression entry, loop dispatch, call entry, and host operation entry. A rejected event creates a typed stop carrying the expression and latches it until the outer evaluation exits. The script catch path propagates it, and unwinding restores the call frame for reuse.
- In metering-only mode, keep reflective method dispatch and the native callable interface. A script callback uses its existing metered frame when entered by the interpreter's reflective call. A native call into a script callback creates a new metered frame.
- Carry restricted script throws in an interpreter-owned exception so the target runtime can classify the exception without inspecting the script's value. A script catch receives the original value.
- Pass the operation's expression to the meter even when argument or receiver evaluation has already advanced the interpreter's current expression. Keep the existing execution path and subclass hooks for default interpreters.

## Risks and trade-offs

The meter counts interpreter dispatch and calls into host code. The embedder is responsible for the work and side effects of operations it approves. The Haxe parser and application-specific language rules remain independent of these controls.
