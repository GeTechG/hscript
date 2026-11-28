import haxe.macro.Expr as MacroExpr;
import haxe.macro.Printer as MacroPrinter;

/**
	The fork's smoke tests: what its consumers rely on, on every target they build for.
	Dependency-free (no haxe.unit, no utest): a failed check prints its name and the run exits 1.
**/
#if hl
private class HostComparable {
	public var comparisons = 0;

	public function new() {}

	@:keep function __compare(other:Dynamic):Int {
		comparisons++;
		return 0;
	}
}
#end

private class MethodInterp extends hscript.Interp {
	override function fcall(o:Dynamic, f:String, args:Array<Dynamic>):Dynamic {
		return f == "custom" ? 17 : super.fcall(o, f, args);
	}
}

class TestMain {
	static var failures = 0;
	static var checks = 0;

	static function println(s:String) {
		#if js
		js.Syntax.code("console.log({0})", s);
		#else
		Sys.println(s);
		#end
	}

	static function exit(code:Int) {
		#if js
		js.Syntax.code("process.exit({0})", code);
		#else
		Sys.exit(code);
		#end
	}

	static function check(name:String, cond:Bool, ?detail:String) {
		checks++;
		if (!cond) {
			failures++;
			println('FAIL $name' + (detail == null ? '' : ': $detail'));
		}
	}

	static function parser():hscript.Parser {
		var p = new hscript.Parser();
		p.allowMetadata = true;
		p.allowTypes = true;
		return p;
	}

	static function parse(src:String):hscript.Expr {
		return parser().parseString(src);
	}

	static function expr(e:hscript.Expr):hscript.Expr.ExprDef {
		return #if hscriptPos e.e #else e #end;
	}

	static function testParserTypesAndMetadata() {
		var e = parse("@:keep @range(0, 1) var speed:Float = 2.5; function f(a:Int, ?b:String):Array<Int> return [a]; f(1)");
		var block = switch (expr(e)) {
			case EBlock(list): list;
			default: null;
		}
		check("parser: block of three", block != null && block.length == 3);
		switch (expr(block[0])) {
			case EMeta(":keep", noArgs, inner):
				check("parser: metadata without args", noArgs == null || noArgs.length == 0);
				switch (expr(inner)) {
					case EMeta("range", args, decl):
						check("parser: metadata args", args.length == 2);
						switch (expr(decl)) {
							case EVar("speed", CTPath(["Float"], null), _):
								check("parser: typed var", true);
							default:
								check("parser: typed var", false, Std.string(decl));
						}
					default:
						check("parser: inner metadata", false, Std.string(inner));
				}
			default:
				check("parser: outer metadata", false, Std.string(block[0]));
		}
		switch (expr(block[1])) {
			case EFunction(args, _, "f", CTPath(["Array"], [CTPath(["Int"], null)])):
				check("parser: typed args", args.length == 2 && args[1].opt == true && args[0].t != null);
			default:
				check("parser: typed function", false, Std.string(block[1]));
		}
	}

	static function testParserRejectsTypesWhenOff() {
		var p = new hscript.Parser();
		var failed = try {
			p.parseString("var x:Int = 1;");
			false;
		} catch (_:Dynamic) true;
		check("parser: types refused without allowTypes", failed);
	}

	static function testMacroConvert() {
		var m = new hscript.Macro({file: "script", min: 0, max: 0});
		var converted:MacroExpr = m.convert(parse("@:keep var x:Int = a + 1; x * 2"));
		var printed = new MacroPrinter().printExpr(converted);
		check("macro: converts outside a macro context", printed.indexOf("var x:Int = a + 1") >= 0
			&& printed.indexOf("@:keep") >= 0
			&& printed.indexOf("x * 2") >= 0, printed);
	}

	static function testInterp() {
		var interp = new hscript.Interp();
		interp.variables.set("base", 40);
		var v:Dynamic = interp.execute(parse("var add = function(a:Int, b:Int):Int return a + b; var s = 0; for (i in 0...3) s += i; add(base, s - 1)"));
		check("interp: typed function and loop", v == 42, Std.string(v));
		var o:Dynamic = interp.execute(parse("var o = {n: 'a'}; o.n += 'b'; o"));
		check("interp: anonymous object", o.n == "ab", Std.string(o));
		var m:Dynamic = interp.execute(parse("@:meta 7"));
		check("interp: metadata is transparent", m == 7, Std.string(m));
	}

	static function expectDenied(interp:hscript.Interp, source:String) {
		expectDeniedExpr(interp, source, parse(source));
	}

	static function expectDeniedExpr(interp:hscript.Interp, source:String, expr:hscript.Expr) {
		var denied = false;
		try {
			interp.execute(expr);
		} catch (error:Dynamic) {
			denied = error == "denied";
		}
		check('policy denied $source', denied, "");
	}

	static function testHostPolicy() {
		var interp = new hscript.Interp();
		var items = [9, 10];
		var host = {value: 4};
		var calls = 0;
		var add = function(v:Int) {
			calls++;
			return host.value + v;
		};
		interp.variables.set("hidden", host);
		interp.allowTypeResolve();
		interp.hostAccess = function(op):Dynamic return switch (op) {
			case Resolve("host"): host;
			case Resolve("items"): items;
			case Resolve("add"): add;
			case Resolve("blocked"): () -> calls++;
			case Resolve("allowedNull"): null;
			case ReadField(o, "value") if (o == host): host.value;
			case ReadField(o, "add") if (o == host): add;
			case WriteField(o, "value", v) if (o == host): host.value = v;
			case ReadIndex(o, i) if (o == items): items[i];
			case WriteIndex(o, i, v) if (o == items): items[i] = v;
			case CallHost(o, f, args) if ((o == null || o == host) && Reflect.compareMethods(f, add)): add(args[0]);
			case Construct("Allowed", args): args[0];
			case Iterate(o) if (o == items):
				var index = 0;
				{hasNext: () -> index < items.length, next: () -> items[index++]};
			case IterateKeyValue(o) if (o == items):
				var index = 0;
				{hasNext: () -> index < items.length, next: () -> {key: index, value: items[index++]}};
			case _: throw "denied";
		};
		var result = interp.execute(parse("host.value += 1; ++host.value; items[0]++; host.add(items[0]) + add(new Allowed(2))"));
		check("policy dispatches approved operations", result == 24 && calls == 2, Std.string(result));
		check("policy can return null", interp.execute(parse("allowedNull == null")) == true, "");
		check("policy supplies iterators", interp.execute(parse("var s = 0; for (v in items) s += v; for (k => v in items) s += k + v; s")) == 41, "");
		check("script functions and ranges need no host access", interp.execute(parse("function sum(n) { var s = 0; for (i in 0...n) s += i; return s; } sum(4)")) == 6, "");
		check("host can invoke a script function", interp.invoke(interp.execute(parse("sum")), [5]) == 10, "");
		for (source in ["hidden", "host.noSuchField", "host.noSuchField = 1", "host[0]", "host[0] = 1", "hidden = 1",
			"new Array()", "trace(1)", "blocked()", "for (v in host) v", "for (k => v in host) v", "host is host"])
			expectDenied(interp, source);
		expectDeniedExpr(interp, "type resolver", hscript.Tools.mk(EIdent("$resolve"), parse("0")));
		check("denied callable never ran", calls == 2, "");
		check("denied writes leave bindings alone", interp.variables.get("hidden") == host, "");
		check("regular exceptions can still be caught", interp.execute(parse("try throw 'ordinary' catch (e:Dynamic) e")) == "ordinary", "");
		check("operators do not coerce a host object", interp.execute(parse("try host + 1 catch (e:Dynamic) 12")) == 12, "");
	}

	static function stopped(interp:hscript.Interp, source:String):hscript.Interp.ExecutionLimit {
		try {
			interp.execute(parser().parseString(source, "meter.hscript"));
		} catch (limit:hscript.Interp.ExecutionLimit) {
			return limit;
		}
		return null;
	}

	static function testExecutionLimits() {
		var interp = new hscript.Interp();
		var loopSteps = 0;
		for (source in ["while (true) continue", "do continue while (true)", "for (i in 0...12) continue", "for (i => v in [1,2,3,4]) continue"]) {
			loopSteps = 0;
			interp.onWork = (kind, _, _) -> kind != Loop || ++loopSteps <= 2;
			var limit = stopped(interp, 'try {\n$source;\n} catch (e:Dynamic) 99');
			check('loop stop reaches host for $source', limit != null && limit.kind == Loop && loopSteps == 3, "");
			#if hscriptPos
			check("loop stop records site", limit != null && limit.expr.origin == "meter.hscript" && limit.expr.line == 2
				&& limit.expr.pmin == 6 && limit.expr.pmax > limit.expr.pmin, "");
			#end
		}
		interp.onWork = (kind, depth, _) -> kind != Call || depth <= 3;
		var limit = stopped(interp, "function f() { try return f() catch (e:Dynamic) return 10; } f()");
		check("recursive call limit reaches host", limit != null && limit.kind == Call && limit.depth == 4, "");
		check("new evaluation starts at depth zero", interp.execute(parse("function g() return 7; g()")) == 7, "");
		var accessCount = 0;
		interp.hostAccess = _ -> ++accessCount;
		interp.onWork = (kind, _, _) -> kind != Host;
		limit = stopped(interp, "try {\n  binding;\n} catch (e:Dynamic) 9");
		check("denied host charge runs before policy", limit != null && limit.kind == Host && accessCount == 0, "");
		interp.onWork = (kind, _, _) -> kind != Expression;
		limit = stopped(interp, "42");
		check("expression work can be rejected", limit != null && limit.kind == Expression, "");
	}

	static function testReentrantLimit() {
		var interp = new hscript.Interp();
		var callback:Dynamic = null;
		var calls = 0;
		interp.hostAccess = function(op):Dynamic return switch (op) {
			case Resolve("hostCall"): 1;
			case CallHost(_, 1, _):
				calls++;
				try interp.invoke(callback, []) catch (_:hscript.Interp.ExecutionLimit) {}
				return 20;
			case _: throw "denied";
		};
		callback = interp.execute(parse("function recurse() return recurse()"));
		interp.onWork = (kind, depth, _) -> kind != Call || depth <= 2;
		var limit = stopped(interp, "try hostCall() catch (e:Dynamic) 99");
		check("host reentry keeps call depth and cannot clear a stop", limit != null && limit.kind == Call && limit.depth == 3 && calls == 1, "");
		check("interpreter can run again after host reentry", interp.execute(parse("21")) == 21, "");
	}

	static function testMeterOnlyCallbacks() {
		var methodInterp = new MethodInterp();
		check("default method dispatch uses the subclass", methodInterp.execute(parse("{}.custom()")) == 17, "");
		var hostSteps = 0;
		methodInterp.onWork = (kind, _, _) -> {
			if (kind == Host) hostSteps++;
			return true;
		};
		check("meter preserves the subclass's method dispatch", methodInterp.execute(parse("{}.custom()")) == 17 && hostSteps == 1, "");

		var interp = new hscript.Interp();
		var nativeCalls = 0;
		interp.variables.set("nativeCall", function(callback:Dynamic) {
			nativeCalls++;
			return Reflect.callMethod(null, callback, [3]);
		});
		var depths = [];
		interp.onWork = (kind, depth, _) -> {
			if (kind == Call) depths.push(depth);
			return depth <= 1;
		};
		var limit = stopped(interp, "function id(x) return x; try nativeCall(id) catch (e:Dynamic) 99");
		check("a native invocation of a script callback enters a call frame", limit != null && limit.kind == Call
			&& depths.join(",") == "1,2" && nativeCalls == 1, "");
		depths = [];
		check("script dispatch enters one call frame", interp.execute(parse("id(4)")) == 4 && depths.join(",") == "1", "");
		depths = [];
		check("method dispatch enters one script call frame", interp.execute(parse("{run: id}.run(5)")) == 5 && depths.join(",") == "1", "");

		var isType = interp.execute(parse("function(v, t) return v is t"));
		interp.onWork = (kind, _, _) -> kind != Host;
		limit = null;
		try Reflect.callMethod(null, isType, [42, Int]) catch (stop:hscript.Interp.ExecutionLimit) limit = stop;
		check("meter can reject a runtime type check on local operands", limit != null && limit.kind == Host
			&& hscript.Tools.expr(limit.expr).match(EBinop("is", _, _)), "");
	}

	static function testDirectExprLimit() {
		var interp = new hscript.Interp();
		interp.onWork = (kind, _, _) -> kind != Expression;
		var limit:hscript.Interp.ExecutionLimit = null;
		try interp.expr(parse("5")) catch (stop:hscript.Interp.ExecutionLimit) limit = stop;
		check("direct expr propagates the limit", limit != null && limit.kind == Expression, "");
		interp.onWork = (_, _, _) -> true;
		check("direct expr resets the limit before the next call", interp.expr(parse("6")) == 6, "");
		interp.onWork = null;
		check("default execution still works after a direct expr limit", interp.execute(parse("7")) == 7, "");
	}

	#if js
	static function testOpaqueHostValues() {
		var probes = 0;
		var fixture = new js.lib.Proxy({}, {
			getPrototypeOf: _ -> {
				probes++;
				return null;
			}
		});
		var interp = new hscript.Interp();
		interp.hostAccess = op -> switch (op) {
			case Resolve("fixture"): fixture;
			case _: throw "denied";
		};
		interp.execute(parse("var f = function() return 0; 0...1"));
		expectDenied(interp, "for (x in fixture) x");
		expectDenied(interp, "fixture()");
		check("throw and catch preserve an opaque value", interp.execute(parse("try throw fixture catch (e:Dynamic) e == fixture")) == true, "");
		var exception:hscript.Interp.ScriptException = null;
		try interp.execute(parse("throw fixture")) catch (error:hscript.Interp.ScriptException) exception = error;
		check("uncaught throw carries an opaque value", exception != null && exception.value == fixture, "");
		check("policy handles opaque values without inspecting their prototype", probes == 0, "");
	}
	#end

	#if hl
	static function testHostEquality() {
		var a = new HostComparable();
		var b = new HostComparable();
		var interp = new hscript.Interp();
		interp.hostAccess = op -> switch (op) {
			case Resolve("a"): a;
			case Resolve("b"): b;
			case _: throw "denied";
		};
		var result = interp.execute(parse("a == a && a != b && a != null && 1 == 1.0"));
		check("host equality uses identity without invoking comparison", result == true && a.comparisons == 0 && b.comparisons == 0, "");
	}
	#end

	static function main() {
		testParserTypesAndMetadata();
		testParserRejectsTypesWhenOff();
		testMacroConvert();
		testInterp();
		testHostPolicy();
		testExecutionLimits();
		testReentrantLimit();
		testMeterOnlyCallbacks();
		testDirectExprLimit();
		#if js
		testOpaqueHostValues();
		#end
		#if hl
		testHostEquality();
		#end
		println('$checks checks, $failures failed');
		if (failures > 0)
			exit(1);
	}
}
