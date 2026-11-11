import haxe.macro.Expr as MacroExpr;
import haxe.macro.Printer as MacroPrinter;

/**
	The fork's smoke tests: what its consumers rely on, on every target they build for.
	Dependency-free (no haxe.unit, no utest): a failed check prints its name and the run exits 1.
**/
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

	static function main() {
		testParserTypesAndMetadata();
		testParserRejectsTypesWhenOff();
		testMacroConvert();
		testInterp();
		println('$checks checks, $failures failed');
		if (failures > 0)
			exit(1);
	}
}
