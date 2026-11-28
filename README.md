hscript
=======

Parse and evalutate Haxe expressions.


In some projects it's sometimes useful to be able to interpret some code dynamically, without recompilation.

Haxe script is a complete subset of the Haxe language.

It is dynamically typed but allows all Haxe expressions apart from type (class,enum,typedef) declarations.

Usage
-----

```haxe
var expr = "var x = 4; 1 + 2 * x";
var parser = new hscript.Parser();
var ast = parser.parseString(expr);
var interp = new hscript.Interp();
trace(interp.execute(ast));
```

In case of a parsing error an `hscript.Expr.Error` is thrown. You can use `parser.line` to check the line number.

You can set some globaly accessible identifiers by using `interp.variables.set("name",value)`

Example
-------

Here's a small example of Haxe Script usage :
```haxe
var script = "
	var sum = 0;
	for( a in angles )
		sum += Math.cos(a);
	sum; 
";
var parser = new hscript.Parser();
var program = parser.parseString(script);
var interp = new hscript.Interp();
interp.variables.set("Math",Math); // share the Math class
interp.variables.set("angles",[0,1,2,3]); // set the angles list
trace( interp.execute(program) ); 
```

This will calculate the sum of the cosines of the angles given as input.

Haxe Script has not been really optimized, and it's not meant to be very fast. But it's entirely crossplatform since it's pure Haxe code (it doesn't use any platform-specific API).

Advanced Usage
--------------

When compiled with `-D hscriptPos` you will get fine error reporting at parsing time.

You can subclass `hscript.Interp` to override behaviors for `get`, `set`, `call`, `fcall` and `cnew`.

### Host policy and execution limits

Set `hostAccess` on an `hscript.Interp` instance to supply its host operations. The callback receives a value of type `hscript.Interp.HostOperation` and returns the operation's result, including `null` when appropriate. Throw to deny an operation. Writes ignore the callback's result.

```haxe
var interp = new hscript.Interp();
interp.hostAccess = function(op):Dynamic {
    return switch (op) {
        case Resolve("bonus"): 7;
        case _: throw "Denied host operation";
    };
};

var remaining = 1000;
interp.onWork = (kind, depth, site) -> depth <= 16 && --remaining >= 0;
var ast = new hscript.Parser().parseString("var score = 0; for (i in 0...3) score += bonus; score", "score.hscript");
try {
    trace(interp.execute(ast));
} catch (limit:hscript.Interp.ExecutionLimit) {
    trace(limit.kind);
    #if hscriptPos
    if (limit.expr != null) trace(limit.expr.origin, limit.expr.line);
    #end
}
```

The policy controls global lookup and writes, field and index access, native calls, construction, type tests, and iterator acquisition. A method call first requests a field read and then requests invocation of the returned value if it is a host callable. The policy also handles writes that initialize object literals. For `Iterate` and `IterateKeyValue`, return a Haxe iterator with trusted `hasNext` and `next` implementations. Script functions, local variables, `true`, `false`, `null`, and numeric ranges are provided by the interpreter. Numeric operators, concatenation, and map literal keys accept scalar operands in this mode. Equality compares host objects by identity. An uncaught script throw reaches the embedder as `hscript.Interp.ScriptException`, with the original value available in `value`.

Choose which values and operations to expose in the callback. Bindings in `interp.variables`, including `trace` and the resolver installed by `allowTypeResolve()`, are available to the policy for explicit exposure. Named script functions have their own bindings. To call a script function returned from `execute`, pass it and its arguments to `interp.invoke(functionValue, args)`. Use the same interpreter and configuration for exported functions.

Set `onWork` independently to receive `Expression`, `Loop`, `Call`, or `Host` events before dispatch. The depth starts at zero and a `Call` event reports the depth the call would enter. Host work includes iterator acquisition and calls to its methods. Return `false` to stop the run. Script catches cannot intercept the stop, and `ExecutionLimit.expr` records the operation site. With `-D hscriptPos`, that includes `origin`, `line`, `pmin`, and `pmax`. An invocation directly from the host can have a null site. The embedder owns its budget and can reset it before the next run. Set the meter before creating script functions that native code will call. With the host policy unset, the meter charges the interpreter's reflective dispatch as host work. Time spent inside a host callback is under the embedder's control.

Leave the callbacks unset to use the default interpreter. The embedding controls apply to `hscript.Interp` and do not require changes to parser-only consumers.

The fork's tests run on eval (`--interp`), JS (Node), and HL/JIT with full dead-code elimination and both position modes. After `tools/setup.sh`, run `test/run.sh` with `hl` on PATH or set `HL` to the executable. To include HL/C, set `HL_C_DIR` to a built HashLink source directory containing `src/hl.h` and `libhl.so`. CI enables all four targets. The JavaScript suite also runs without the haxelib macro to verify that range iteration retains its methods under full DCE.

You can add more binary and unary operations to the parser by setting `opPriority`, `opRightAssoc` and `unops` content.

You can use `parser.allowJSON` to allow JSON data.

You can use `parser.allowTypes` to parse types for local vars, exceptions, function args and return types. Types are ignored by the interpreter.

You can use `parser.allowMetadata` to parse metadata before expressions on in anonymous types. Metadata are ignored by the interpreter.

You can use `new hscript.Macro(pos).convert(ast)` to convert an hscript AST to a Haxe macros one.

You can use `hscript.Checker` in order to type check and even get completion, using `haxe -xml` output for type information.

Limitations
-----------

Compared to Haxe, limitations are :

- `switch` construct is supported but not pattern matching (no variable capture, we use strict equality to compare `case` values and `switch` value)
- only one variable declaration is allowed in `var`
- the parser supports optional types for `var` and `function` if `allowTypes` is set, but the interpreter ignores them
- you can enable per-expression position tracking by compiling with `-D hscriptPos`
- you can parse some type declarations (import, class, typedef, etc.) with parseModule

Install
-------

In order to install Haxe Script, use `haxelib install hscript` and compile your program with `-lib hscript`.

These are the main required files in hscript :

  - `hscript.Expr` : contains enums declarations
  - `hscript.Parser` : a small parser that turns a string into an expression structure (AST)
  - `hscript.Interp` : a small interpreter that execute the AST and returns the latest evaluated value

Some other optional files :
  
  - `hscript.Async` : converts Expr into asynchronous version
  - `hscript.Bytes` : Expr serializer/unserializer
  - `hscript.Checker` : type checking and completion for hscript Expr
  - `hscript.Macro` : convert Haxe macro into hscript Expr
  - `hscript.Printer` : convert hscript Expr to String
  - `hscript.Tools` : utility functions (map/iter)
 
