/*
 * Copyright (C)2008-2017 Haxe Foundation
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 * DEALINGS IN THE SOFTWARE.
 */
package hscript;
import haxe.PosInfos;
import hscript.Expr;
import haxe.Constraints.IMap;

enum HostOperation {
	Resolve(name:String);
	WriteGlobal(name:String, value:Dynamic);
	ReadField(receiver:Dynamic, name:String);
	WriteField(receiver:Dynamic, name:String, value:Dynamic);
	ReadIndex(receiver:Dynamic, index:Dynamic);
	WriteIndex(receiver:Dynamic, index:Dynamic, value:Dynamic);
	CallHost(receiver:Dynamic, callable:Dynamic, args:Array<Dynamic>);
	Construct(name:String, args:Array<Dynamic>);
	TypeCheck(value:Dynamic, type:Dynamic);
	Iterate(value:Dynamic);
	IterateKeyValue(value:Dynamic);
}

enum WorkKind {
	Expression;
	Loop;
	Call;
	Host;
}

class ExecutionLimit {
	public var kind(default,null) : WorkKind;
	public var depth(default,null) : Int;
	public var expr(default,null) : Null<Expr>;

	private function new(kind, depth, expr) {
		this.kind = kind;
		this.depth = depth;
		this.expr = expr;
	}
}

class ScriptException extends haxe.Exception {
	public var value(default,null) : Dynamic;

	public function new(value) {
		super("Script threw a value");
		this.value = value;
	}
}

private class ScriptFunction {
	public var owner(default,null) : Interp;
	public var run(default,null) : Array<Dynamic> -> Dynamic;

	public function new(owner, run) {
		this.owner = owner;
		this.run = run;
	}
}

private class ScriptRange extends IntIterator {
	public var owner(default,null) : Interp;

	public function new(owner, min, max) {
		super(min,max);
		this.owner = owner;
	}
}

private enum Stop {
	SBreak;
	SContinue;
	SReturn;
}

class Interp {

	public var variables : Map<String,Dynamic>;
	public var hostAccess : Null<HostOperation -> Dynamic>;
	public var onWork : Null<(kind:WorkKind, depth:Int, site:Null<Expr>) -> Bool>;

	var scriptGlobals : Map<String,Dynamic>;
	#if js
	var ownedFunctions : js.lib.WeakMap<ScriptFunction>;
	var ownedRanges : js.lib.WeakMap<Bool>;
	#end
	var forwardedCallee : Dynamic;
	var callDepth = 0;
	var evaluating = false;
	var workStop : Null<ExecutionLimit>;
	var locals : Map<String,{ r : Dynamic }>;
	var binops : Map<String, Expr -> Expr -> Dynamic >;

	var depth : Int;
	var inTry : Bool;
	var declared : Array<{ n : String, old : { r : Dynamic } }>;
	var returnValue : Dynamic;

	#if hscriptPos
	var curExpr : Expr;
	#end

	public function new() {
		locals = new Map();
		declared = new Array();
		resetVariables();
		initOps();
	}

	public function allowTypeResolve() {
		variables.set("$resolve", resolveType);
	}

	#if js
	static var ABS_CACHE = new Map<String,Dynamic>();
	#end
	function resolveType( path : String ) : Dynamic {
		#if js
		// abstract type is not part of the class map
		if( path.charCodeAt(0) == '#'.code ) {
			var c = ABS_CACHE.get(path);
			if( c != null ) return c;
			c = js.Lib.eval(path.substr(1));
			if( c != null ) {
				ABS_CACHE.set(path,c);
				return c;
			}
		}
		#end
		var c = std.Type.resolveClass(path);
		if( c != null ) return c;
		var e = std.Type.resolveEnum(path);
		if( e != null ) return e;
		throw "Invalid type "+path;
	}

	private function resetVariables(){
		variables = new Map<String,Dynamic>();
		variables.set("null",null);
		variables.set("true",true);
		variables.set("false",false);
		variables.set("trace", Reflect.makeVarArgs(function(el) {
			var inf = posInfos();
			var v = el.shift();
			if( el.length > 0 ) inf.customParams = el;
			haxe.Log.trace(Std.string(v), inf);
		}));
	}

	public function posInfos(): PosInfos {
		#if hscriptPos
			if (curExpr != null)
				return cast { fileName : curExpr.origin, lineNumber : curExpr.line };
		#end
		return cast { fileName : "hscript", lineNumber : 0 };
	}

	function initOps() {
		var me = this;
		binops = new Map();
		binops.set("+",function(e1,e2) return me.scalar(me.expr(e1)) + me.scalar(me.expr(e2)));
		binops.set("-",function(e1,e2) return me.scalar(me.expr(e1)) - me.scalar(me.expr(e2)));
		binops.set("*",function(e1,e2) return me.scalar(me.expr(e1)) * me.scalar(me.expr(e2)));
		binops.set("/",function(e1,e2) return me.scalar(me.expr(e1)) / me.scalar(me.expr(e2)));
		binops.set("%",function(e1,e2) return me.scalar(me.expr(e1)) % me.scalar(me.expr(e2)));
		binops.set("&",function(e1,e2) return me.scalar(me.expr(e1)) & me.scalar(me.expr(e2)));
		binops.set("|",function(e1,e2) return me.scalar(me.expr(e1)) | me.scalar(me.expr(e2)));
		binops.set("^",function(e1,e2) return me.scalar(me.expr(e1)) ^ me.scalar(me.expr(e2)));
		binops.set("<<",function(e1,e2) return me.scalar(me.expr(e1)) << me.scalar(me.expr(e2)));
		binops.set(">>",function(e1,e2) return me.scalar(me.expr(e1)) >> me.scalar(me.expr(e2)));
		binops.set(">>>",function(e1,e2) return me.scalar(me.expr(e1)) >>> me.scalar(me.expr(e2)));
		binops.set("==",function(e1,e2) return me.equal(me.expr(e1),me.expr(e2)));
		binops.set("!=",function(e1,e2) return !me.equal(me.expr(e1),me.expr(e2)));
		binops.set(">=",function(e1,e2) return me.scalar(me.expr(e1)) >= me.scalar(me.expr(e2)));
		binops.set("<=",function(e1,e2) return me.scalar(me.expr(e1)) <= me.scalar(me.expr(e2)));
		binops.set(">",function(e1,e2) return me.scalar(me.expr(e1)) > me.scalar(me.expr(e2)));
		binops.set("<",function(e1,e2) return me.scalar(me.expr(e1)) < me.scalar(me.expr(e2)));
		binops.set("||",function(e1,e2) return me.equal(me.expr(e1),true) || me.equal(me.expr(e2),true));
		binops.set("&&",function(e1,e2) return me.equal(me.expr(e1),true) && me.equal(me.expr(e2),true));
		binops.set("=",assign);
		binops.set("...",function(e1,e2) {
			var min = me.scalar(me.expr(e1));
			var max = me.scalar(me.expr(e2));
			return me.makeRange(min,max);
		});
		binops.set("is",function(e1,e2) return me.typeMatches(me.expr(e1),me.expr(e2)));
		binops.set("??",function(e1,e2) {
			var v1 : Dynamic = me.expr(e1);
			return if( v1 != null ) v1 else me.expr(e2);
		});
		assignOp("+=",function(v1:Dynamic,v2:Dynamic) return v1 + v2);
		assignOp("-=",function(v1:Float,v2:Float) return v1 - v2);
		assignOp("*=",function(v1:Float,v2:Float) return v1 * v2);
		assignOp("/=",function(v1:Float,v2:Float) return v1 / v2);
		assignOp("%=",function(v1:Float,v2:Float) return v1 % v2);
		assignOp("&=",function(v1,v2) return v1 & v2);
		assignOp("|=",function(v1,v2) return v1 | v2);
		assignOp("^=",function(v1,v2) return v1 ^ v2);
		assignOp("<<=",function(v1,v2) return v1 << v2);
		assignOp(">>=",function(v1,v2) return v1 >> v2);
		assignOp(">>>=",function(v1,v2) return v1 >>> v2);
	}

	inline function typeMatches( value : Dynamic, type : Dynamic ) : Bool {
		return #if (haxe_ver >= 4.2) Std.isOfType #else Std.is #end (value,type);
	}

	inline function equal( a : Dynamic, b : Dynamic ) : Bool {
		#if js
		if( hostAccess != null ) return js.Syntax.strictEq(a,b);
		#elseif hl
		if( hostAccess != null && a != null && b != null ) {
			// HashLink dynamic equality can call a class's __compare method.
			if( (a is String) && (b is String) || (a is Float) && (b is Float) || (a is Bool) && (b is Bool) )
				return a == b;
			return hl.Api.comparePointer(a,b) == 0;
		}
		#end
		return a == b;
	}

	inline function scalar( v : Dynamic ) : Dynamic {
		if( hostAccess != null && v != null ) {
			#if js
			switch( js.Syntax.typeof(v) ) {
			case "number", "string", "boolean":
			default: error(ECustom("Expected a scalar operand"));
			}
			#else
			if( !(v is Float) && !(v is String) && !(v is Bool) )
				error(ECustom("Expected a scalar operand"));
			#end
		}
		return v;
	}

	function setVar( name : String, v : Dynamic ) {
		variables.set(name, v);
		return v;
	}

	function assign( e1 : Expr, e2 : Expr ) : Dynamic {
		var v = expr(e2);
		switch( Tools.expr(e1) ) {
		case EIdent(id):
			var l = locals.get(id);
			if( l == null )
				writeGlobal(id,v,e1)
			else
				l.r = v;
		case EField(e,f):
			v = writeField(expr(e),f,v,e1);
		case EArray(e, index):
			var arr:Dynamic = expr(e);
			var index:Dynamic = expr(index);
			writeIndex(arr,index,v,e1);

		default:
			error(EInvalidOp("="));
		}
		return v;
	}

	function assignOp( op, fop : Dynamic -> Dynamic -> Dynamic ) {
		var me = this;
		binops.set(op,function(e1,e2) return me.evalAssignOp(op,fop,e1,e2));
	}

	function evalAssignOp(op,fop:Dynamic->Dynamic->Dynamic,e1,e2) : Dynamic {
		var v;
		switch( Tools.expr(e1) ) {
		case EIdent(id):
			var l = locals.get(id);
			v = fop(scalar(expr(e1)),scalar(expr(e2)));
			if( l == null )
				writeGlobal(id,v,e1)
			else
				l.r = v;
		case EField(e,f):
			var obj = expr(e);
			v = fop(scalar(readField(obj,f,e1)),scalar(expr(e2)));
			v = writeField(obj,f,v,e1);
		case EArray(e, index):
			var arr:Dynamic = expr(e);
			var index:Dynamic = expr(index);
			v = fop(scalar(readIndex(arr,index,e1)),scalar(expr(e2)));
			writeIndex(arr,index,v,e1);
		default:
			return error(EInvalidOp(op));
		}
		return v;
	}

	function increment( e : Expr, prefix : Bool, delta : Int ) : Dynamic {
		var site = e;
		#if hscriptPos
		curExpr = e;
		var e = e.e;
		#end
		switch(e) {
		case EIdent(id):
			var l = locals.get(id);
			var v : Dynamic = scalar(l == null ? lookup(id,site) : l.r);
			if( prefix ) {
				v += delta;
				if( l == null ) writeGlobal(id,v,site) else l.r = v;
			} else
				if( l == null ) writeGlobal(id,v + delta,site) else l.r = v + delta;
			return v;
		case EField(e,f):
			var obj = expr(e);
			var v : Dynamic = scalar(readField(obj,f,site));
			if( prefix ) {
				v += delta;
				writeField(obj,f,v,site);
			} else
				writeField(obj,f,v + delta,site);
			return v;
		case EArray(e, index):
			var arr:Dynamic = expr(e);
			var index:Dynamic = expr(index);
			var v = scalar(readIndex(arr,index,site));
			if( prefix ) {
				v += delta;
				writeIndex(arr,index,v,site);
			} else
				writeIndex(arr,index,v + delta,site);
			return v;
		default:
			return error(EInvalidOp((delta > 0)?"++":"--"));
		}
	}

	public function execute( expr : Expr ) : Dynamic {
		if( evaluating ) throw "Cannot call execute during evaluation";
		depth = 0;
		locals = new Map();
		declared = new Array();
		if( hostAccess == null && onWork == null )
			return exprReturn(expr);
		inTry = false;
		returnValue = null;
		return evaluate(() -> exprReturn(expr));
	}

	public function invoke( f : Dynamic, args : Array<Dynamic> ) : Dynamic {
		if( evaluating )
			return invokeValue(null,f,args,null);
		return evaluate(() -> invokeValue(null,f,args,null));
	}

	function evaluate( run : Void -> Dynamic ) : Dynamic {
		var oldDecl = declared.length;
		evaluating = true;
		workStop = null;
		try {
			var result = run();
			checkStopped();
			evaluating = false;
			return result;
		} catch( err : Dynamic ) {
			restore(oldDecl);
			evaluating = false;
			var stop = workStop;
			workStop = null;
			if( stop != null ) throw stop;
			throw err;
		}
	}

	inline function checkStopped() {
		if( workStop != null ) throw workStop;
	}

	function charge( kind : WorkKind, site : Null<Expr> ) {
		checkStopped();
		if( onWork != null ) {
			var level = kind == Call ? callDepth + 1 : callDepth;
			var allowed = onWork(kind,level,site);
			checkStopped();
			if( !allowed ) {
				#if hscriptPos
				if( site != null ) curExpr = site;
				#end
				workStop = @:privateAccess new ExecutionLimit(kind,level,site);
				throw workStop;
			}
		}
	}

	function callFrame( run : Void -> Dynamic, site : Null<Expr> ) : Dynamic {
		charge(Call,site);
		callDepth++;
		try {
			var result = run();
			callDepth--;
			return result;
		} catch( err : Dynamic ) {
			callDepth--;
			throw err;
		}
	}

	inline function hostOperation( op : HostOperation, site : Null<Expr> ) : Dynamic {
		charge(Host,site);
		var result = hostAccess(op);
		checkStopped();
		return result;
	}

	function exprReturn(e) : Dynamic {
		try {
			return expr(e);
		} catch( e : Stop ) {
			switch( e ) {
			case SBreak: throw "Invalid break";
			case SContinue: throw "Invalid continue";
			case SReturn:
				var v = returnValue;
				returnValue = null;
				return v;
			}
		}
		return null;
	}

	function duplicate<T>( h : Map<String,T> ) {
		var h2 = new Map();
		for( k in h.keys() )
			h2.set(k,h.get(k));
		return h2;
	}

	function restore( old : Int ) {
		while( declared.length > old ) {
			var d = declared.pop();
			locals.set(d.n,d.old);
		}
	}

	inline function error(e : #if hscriptPos ErrorDef #else Error #end, rethrow=false ) : Dynamic {
		#if hscriptPos var e = new Error(e, curExpr.pmin, curExpr.pmax, curExpr.origin, curExpr.line); #end
		if( rethrow ) this.rethrow(e) else throw e;
		return null;
	}

	inline function rethrow( e : Dynamic ) {
		#if hl
		hl.Api.rethrow(e);
		#else
		throw e;
		#end
	}

	function resolve( id : String ) : Dynamic {
		var v = variables.get(id);
		if( v == null && !variables.exists(id) )
			error(EUnknownVariable(id));
		return v;
	}

	public function expr( e : Expr ) : Dynamic {
		if( !evaluating && (hostAccess != null || onWork != null) )
			return evaluate(() -> evaluateExpr(e));
		return evaluateExpr(e);
	}

	function evaluateExpr( e : Expr ) : Dynamic {
		var site = e;
		charge(Expression,site);
		#if hscriptPos
		curExpr = e;
		var e = e.e;
		#end
		switch( e ) {
		case EConst(c):
			switch( c ) {
			case CInt(v): return v;
			case CFloat(f): return f;
			case CString(s): return s;
			}
		case EIdent(id):
			var l = locals.get(id);
			if( l != null )
				return l.r;
			return lookup(id,site);
		case EVar(n,_,e):
			declared.push({ n : n, old : locals.get(n) });
			locals.set(n,{ r : (e == null)?null:expr(e) });
			return null;
		case EParent(e):
			return expr(e);
		case EBlock(exprs):
			var old = declared.length;
			var v = null;
			for( e in exprs )
				v = expr(e);
			restore(old);
			return v;
		case EField(e,f):
			return readField(expr(e),f,site);
		case EBinop(op,e1,e2):
			if( op == "is" && (hostAccess != null || onWork != null) ) {
				var value = expr(e1);
				var type = expr(e2);
				if( hostAccess != null )
					return hostOperation(TypeCheck(value,type),site);
				charge(Host,site);
				return typeMatches(value,type);
			}
			var fop = binops.get(op);
			if( fop == null ) error(EInvalidOp(op));
			return fop(e1,e2);
		case EUnop(op,prefix,e):
			switch(op) {
			case "!":
				return !equal(expr(e),true);
			case "-":
				return -scalar(expr(e));
			case "++":
				return increment(e,prefix,1);
			case "--":
				return increment(e,prefix,-1);
			case "~":
				return ~scalar(expr(e));
			default:
				error(EInvalidOp(op));
			}
		case ECall(e,params):
			var args = new Array();
			for( p in params )
				args.push(expr(p));

			switch( Tools.expr(e) ) {
			case EField(e,f):
				var obj = expr(e);
				if( obj == null ) error(EInvalidAccess(f));
				if( hostAccess != null )
					return invokeValue(obj,readField(obj,f,site),args,site);
				if( onWork == null )
					return fcall(obj,f,args);
				return callFrame(() -> {
					charge(Host,site);
					return fcall(obj,f,args);
				},site);
			default:
				return invokeValue(null,expr(e),args,site);
			}
		case EIf(econd,e1,e2):
			return if( equal(expr(econd),true) ) expr(e1) else if( e2 == null ) null else expr(e2);
		case EWhile(econd,e):
			whileLoop(econd,e,site);
			return null;
		case EDoWhile(econd,e):
			doWhileLoop(econd,e,site);
			return null;
		case EFor(v,it,e):
			forLoop(v,it,e,site);
			return null;
		case EForGen(it,e):
			Tools.getKeyIterator(it, function(vk,vv,it) {
				if( vk == null ) {
					#if hscriptPos
					curExpr = it;
					#end
					error(ECustom("Invalid for expression"));
					return;
				}
				forKeyValueLoop(vk,vv,it,e,site);
			});
			return null;
		case EBreak:
			throw SBreak;
		case EContinue:
			throw SContinue;
		case EReturn(e):
			returnValue = e == null ? null : expr(e);
			throw SReturn;
		case EFunction(params,fexpr,name,_):
			var capturedLocals = duplicate(locals);
			var me = this;
			var hasOpt = false, minParams = 0;
			for( p in params )
				if( p.opt )
					hasOpt = true;
				else
					minParams++;
			var f = function(args:Array<Dynamic>) {
				if( ( (args == null) ? 0 : args.length ) != params.length ) {
					if( args.length < minParams ) {
						var str = "Invalid number of parameters. Got " + args.length + ", required " + minParams;
						if( name != null ) str += " for function '" + name+"'";
						error(ECustom(str));
					}
					// make sure mandatory args are forced
					var args2 = [];
					var extraParams = args.length - minParams;
					var pos = 0;
					for( p in params )
						if( p.opt ) {
							if( extraParams > 0 ) {
								args2.push(args[pos++]);
								extraParams--;
							} else
								args2.push(null);
						} else
							args2.push(args[pos++]);
					args = args2;
				}
				var old = me.locals, depth = me.depth;
				me.depth++;
				me.locals = me.duplicate(capturedLocals);
				for( i in 0...params.length )
					me.locals.set(params[i].name,{ r : args[i] });
				var r = null;
				var oldDecl = declared.length;
				if( inTry || evaluating )
					try {
						r = me.exprReturn(fexpr);
					} catch( e : Dynamic ) {
						restore(oldDecl);
						me.locals = old;
						me.depth = depth;
						#if neko
						neko.Lib.rethrow(e);
						#else
						throw e;
						#end
					}
				else
					r = me.exprReturn(fexpr);
				restore(oldDecl);
				me.locals = old;
				me.depth = depth;
				return r;
			};
			var f : Dynamic = makeScriptFunction(f);
			if( name != null ) {
				if( depth == 0 ) {
					// global function
					if( hostAccess == null )
						variables.set(name,f);
					else {
						if( scriptGlobals == null ) scriptGlobals = new Map();
						scriptGlobals.set(name,f);
					}
				} else {
					// function-in-function is a local function
					declared.push( { n : name, old : locals.get(name) } );
					var ref = { r : f };
					locals.set(name, ref);
					capturedLocals.set(name, ref); // allow self-recursion
				}
			}
			return f;
		case EArrayDecl(arr):
			if( arr.length > 0 && Tools.expr(arr[0]).match(EBinop("=>", _)) ) {
				var keys = [];
				var values = [];
				for( e in arr ) {
					switch(Tools.expr(e)) {
					case EBinop("=>", eKey, eValue):
						keys.push(scalar(expr(eKey)));
						values.push(expr(eValue));
					default:
						#if hscriptPos
						curExpr = e;
						#end
						error(ECustom("Invalid map key=>value expression"));
					}
				}
				return makeMap(keys,values);
			} else {
				var a = new Array();
				for( e in arr )
					a.push(expr(e));
				return a;
			}
		case EArray(e, index):
			var arr:Dynamic = expr(e);
			var index:Dynamic = expr(index);
			return readIndex(arr,index,site);
		case ENew(cl,params):
			var a = new Array();
			for( e in params )
				a.push(expr(e));
			if( hostAccess == null && onWork == null )
				return cnew(cl,a);
			return callFrame(() -> {
				if( hostAccess != null )
					return hostOperation(Construct(cl,a),site);
				charge(Host,site);
				return cnew(cl,a);
			},site);
		case EThrow(e):
			var value = expr(e);
			if( hostAccess != null )
				throw new ScriptException(value);
			throw value;
		case ETry(e,n,_,ecatch):
			var old = declared.length;
			var oldTry = inTry;
			try {
				inTry = true;
				var v : Dynamic = expr(e);
				restore(old);
				inTry = oldTry;
				return v;
			} catch( err : Stop ) {
				inTry = oldTry;
				throw err;
			} catch( err : Dynamic ) {
				// restore vars
				restore(old);
				inTry = oldTry;
				checkStopped();
				if( evaluating && (err is ExecutionLimit) ) {
					workStop = cast err;
					throw workStop;
				}
				// declare 'v'
				declared.push({ n : n, old : locals.get(n) });
				var value = hostAccess != null && (err is ScriptException) ? (cast err : ScriptException).value : err;
				locals.set(n,{ r : value });
				var v : Dynamic = expr(ecatch);
				restore(old);
				return v;
			}
		case EObject(fl):
			var o = {};
			for( f in fl )
				writeField(o,f.name,expr(f.e),site);
			return o;
		case ETernary(econd,e1,e2):
			return if( equal(expr(econd),true) ) expr(e1) else expr(e2);
		case ESwitch(e, cases, def):
			var val : Dynamic = expr(e);
			var match = false;
			for( c in cases ) {
				for( v in c.values )
					if( equal(expr(v),val) ) {
						match = true;
						break;
					}
				if( match ) {
					val = expr(c.expr);
					break;
				}
			}
			if( !match )
				val = def == null ? null : expr(def);
			return val;
		case EMeta(meta, args, e):
			return exprMeta(meta, args, e);
		case ECheckType(e,_), ECast(e,_):
			return expr(e);
		}
		return null;
	}

	function exprMeta(meta:String,args:Array<Expr>,e) : Dynamic {
		return expr(e);
	}

	function doWhileLoop(econd,e,site) {
		var old = declared.length;
		do {
			charge(Loop,site);
			if( !loopRun(() -> expr(e)) )
				break;
		}
		while( equal(expr(econd),true) );
		restore(old);
	}

	function whileLoop(econd,e,site) {
		var old = declared.length;
		while( equal(expr(econd),true) ) {
			charge(Loop,site);
			if( !loopRun(() -> expr(e)) )
				break;
		}
		restore(old);
	}

	function makeIterator( v : Dynamic ) : Iterator<Dynamic> {
		#if js
		// don't use try/catch (very slow)
		if( v is Array )
			return (v : Array<Dynamic>).iterator();
		if( v.iterator != null ) v = v.iterator();
		#else
		#if (cpp) if ( v.iterator != null ) #end
			try v = v.iterator() catch( e : Dynamic ) {
				checkStopped();
				if( e is ExecutionLimit ) throw e;
			}
		#end
		if( v.hasNext == null || v.next == null ) error(EInvalidIterator(v));
		return v;
	}

	function makeKeyValueIterator( v : Dynamic ) : KeyValueIterator<Dynamic,Dynamic> {
		#if js
		// don't use try/catch (very slow)
		if( v is Array )
			return (v : Array<Dynamic>).keyValueIterator();
		if( v.keyValueIterator != null ) v = v.keyValueIterator();
		#else
		try v = v.keyValueIterator() catch( e : Dynamic ) {
			checkStopped();
			if( e is ExecutionLimit ) throw e;
		}
		#end
		if( v.hasNext == null || v.next == null ) error(EInvalidIterator(v));
		return v;
	}

	function forLoop(n,it,e,site) {
		var old = declared.length;
		declared.push({ n : n, old : locals.get(n) });
		var value : Dynamic = expr(it);
		var nativeRange = hostAccess != null && ownsRange(value);
		var it : Iterator<Dynamic>;
		if( hostAccess == null ) {
			charge(Host,site);
			it = makeIterator(value);
		} else if( nativeRange )
			it = rangeIterator(cast value);
		else
			it = hostOperation(Iterate(value),site);
		while( true ) {
			if( !nativeRange ) charge(Host,site);
			if( !it.hasNext() ) break;
			charge(Loop,site);
			if( !nativeRange ) charge(Host,site);
			locals.set(n,{ r : it.next() });
			if( !loopRun(() -> expr(e)) )
				break;
		}
		restore(old);
	}

	function forKeyValueLoop(vk,vv,it,e,site) {
		var old = declared.length;
		declared.push({ n : vk, old : locals.get(vk) });
		declared.push({ n : vv, old : locals.get(vv) });
		var value : Dynamic = expr(it);
		var it : KeyValueIterator<Dynamic,Dynamic>;
		if( hostAccess != null )
			it = hostOperation(IterateKeyValue(value),site);
		else {
			charge(Host,site);
			it = makeKeyValueIterator(value);
		}
		while( true ) {
			charge(Host,site);
			if( !it.hasNext() ) break;
			charge(Loop,site);
			charge(Host,site);
			var v = it.next();
			locals.set(vk,{ r : v.key });
			locals.set(vv,{ r : v.value });
			if( !loopRun(() -> expr(e)) )
				break;
		}
		restore(old);
	}

	inline function loopRun( f : Void -> Void ) {
		var cont = true;
		try {
			f();
		} catch( err : Stop ) {
			switch( err ) {
			case SContinue:
			case SBreak:
				cont = false;
			case SReturn:
				throw err;
			}
		}
		return cont;
	}

	inline function isMap(o:Dynamic):Bool {
		return (o is IMap);
	}

	inline function getMapValue(map:Dynamic, key:Dynamic):Dynamic {
		return cast(map, haxe.Constraints.IMap<Dynamic, Dynamic>).get(key);
	}

	inline function setMapValue(map:Dynamic, key:Dynamic, value:Dynamic):Void {
		cast(map, haxe.Constraints.IMap<Dynamic, Dynamic>).set(key, value);
	}

	function makeMap( keys : Array<Dynamic>, values : Array<Dynamic> ) : Dynamic {
		var isAllString:Bool = true;
		var isAllInt:Bool = true;
		var isAllObject:Bool = true;
		var isAllEnum:Bool = true;
		for( key in keys ) {
			isAllString = isAllString && (key is String);
			isAllInt = isAllInt && (key is Int);
			isAllObject = isAllObject && Reflect.isObject(key);
			isAllEnum = isAllEnum && Reflect.isEnumValue(key);
		}

		#if (haxe_ver >= 4.1)
		if( isAllInt ) {
			var m = new Map<Int,Dynamic>();
			for( i => key in keys )
				m.set(key, values[i]);
			return m;
		}
		if( isAllString ) {
			var m = new Map<String,Dynamic>();
			for( i => key in keys )
				m.set(key, values[i]);
			return m;
		}
		if( isAllEnum ) {
			var m = new haxe.ds.EnumValueMap<Dynamic,Dynamic>();
			for( i => key in keys )
				m.set(key, values[i]);
			return m;
		}
		if( isAllObject ) {
			var m = new Map<{},Dynamic>();
			for( i => key in keys )
				m.set(key, values[i]);
			return m;
		}
		#else
		var m:Dynamic = {
			if ( isAllInt ) new haxe.ds.IntMap<Dynamic>();
			else if ( isAllString ) new haxe.ds.StringMap<Dynamic>();
			else if ( isAllEnum ) new haxe.ds.EnumValueMap<Dynamic, Dynamic>();
			else if ( isAllObject ) new haxe.ds.ObjectMap<Dynamic, Dynamic>();
			else null;
		}
		if( m != null ) {
			for ( n in 0...keys.length )
				setMapValue(m, keys[n], values[n]);
			return m;
		}
		#end
		error(ECustom("Invalid map keys "+keys));
		return null;
	}

	function lookup( name : String, site : Expr ) : Dynamic {
		if( hostAccess != null ) {
			switch( name ) {
			case "true": return true;
			case "false": return false;
			case "null": return null;
			default:
			}
			if( scriptGlobals != null && scriptGlobals.exists(name) )
				return scriptGlobals.get(name);
			return hostOperation(Resolve(name),site);
		}
		charge(Host,site);
		return resolve(name);
	}

	function writeGlobal( name : String, value : Dynamic, site : Expr ) : Dynamic {
		if( hostAccess != null ) {
			if( scriptGlobals != null && scriptGlobals.exists(name) )
				scriptGlobals.set(name,value);
			else
				hostOperation(WriteGlobal(name,value),site);
			return value;
		}
		charge(Host,site);
		return setVar(name,value);
	}

	inline function readField( o : Dynamic, f : String, site : Expr ) : Dynamic {
		if( hostAccess != null ) return hostOperation(ReadField(o,f),site);
		charge(Host,site);
		return get(o,f);
	}

	inline function writeField( o : Dynamic, f : String, v : Dynamic, site : Expr ) : Dynamic {
		if( hostAccess != null ) {
			hostOperation(WriteField(o,f,v),site);
			return v;
		}
		charge(Host,site);
		return set(o,f,v);
	}

	inline function readIndex( o : Dynamic, i : Dynamic, site : Expr ) : Dynamic {
		if( hostAccess != null ) return hostOperation(ReadIndex(o,i),site);
		charge(Host,site);
		return isMap(o) ? getMapValue(o,i) : o[i];
	}

	inline function writeIndex( o : Dynamic, i : Dynamic, v : Dynamic, site : Expr ) {
		if( hostAccess != null )
			hostOperation(WriteIndex(o,i,v),site);
		else {
			charge(Host,site);
			if( isMap(o) ) setMapValue(o,i,v) else o[i] = v;
		}
	}

	function invokeValue( o : Dynamic, f : Dynamic, args : Array<Dynamic>, site : Null<Expr> ) : Dynamic {
		if( hostAccess == null && onWork == null )
			return call(o,f,args);
		return callFrame(() -> {
			if( hostAccess != null ) {
				var script = ownedFunction(f);
				return script == null ? hostOperation(CallHost(o,f,args),site) : script.run(args);
			}
			charge(Host,site);
			return forwardCall(o,f,args);
		},site);
	}

	function makeScriptFunction( body : Array<Dynamic> -> Dynamic ) : Dynamic {
		if( hostAccess != null ) {
			var script = new ScriptFunction(this,body);
			#if js
			if( ownedFunctions == null ) ownedFunctions = new js.lib.WeakMap();
			ownedFunctions.set(script,script);
			#end
			return script;
		}
		if( onWork == null ) return Reflect.makeVarArgs(body);

		var callable : Dynamic = null;
		callable = Reflect.makeVarArgs(function(args) {
			if( onWork == null ) return body(args);
			if( forwardedCallee != null && Reflect.compareMethods(forwardedCallee,callable) ) {
				// The interpreter already charged the frame for this call.
				forwardedCallee = null;
				return body(args);
			}
			var run = () -> callFrame(() -> body(args),null);
			return evaluating ? run() : evaluate(run);
		});
		return callable;
	}

	function ownedFunction( value : Dynamic ) : Null<ScriptFunction> {
		#if js
		return ownedFunctions == null ? null : ownedFunctions.get(value);
		#else
		if( value is ScriptFunction ) {
			var script : ScriptFunction = cast value;
			if( script.owner == this ) return script;
		}
		return null;
		#end
	}

	function forwardCall( o : Dynamic, f : Dynamic, args : Array<Dynamic> ) : Dynamic {
		var previous = forwardedCallee;
		forwardedCallee = f;
		try {
			var result = call(o,f,args);
			forwardedCallee = previous;
			return result;
		} catch( err : Dynamic ) {
			forwardedCallee = previous;
			throw err;
		}
	}

	function makeRange( min : Int, max : Int ) : IntIterator {
		if( hostAccess == null ) return new IntIterator(min,max);
		var range = new ScriptRange(this,min,max);
		#if js
		if( ownedRanges == null ) ownedRanges = new js.lib.WeakMap();
		ownedRanges.set(range,true);
		#end
		return range;
	}

	function ownsRange( value : Dynamic ) : Bool {
		#if js
		return ownedRanges != null && ownedRanges.has(value);
		#else
		return (value is ScriptRange) && (cast value : ScriptRange).owner == this;
		#end
	}

	function rangeIterator( range : IntIterator ) : Iterator<Dynamic> {
		return { hasNext : range.hasNext, next : range.next };
	}

	function get( o : Dynamic, f : String ) : Dynamic {
		if ( o == null ) error(EInvalidAccess(f));
		return {
			#if php
				// https://github.com/HaxeFoundation/haxe/issues/4915
				try {
					Reflect.getProperty(o, f);
				} catch (e:Dynamic) {
					checkStopped();
					if( e is ExecutionLimit ) throw e;
					Reflect.field(o, f);
				}
			#else
				Reflect.getProperty(o, f);
			#end
		}
	}

	function set( o : Dynamic, f : String, v : Dynamic ) : Dynamic {
		if( o == null ) error(EInvalidAccess(f));
		Reflect.setProperty(o,f,v);
		return v;
	}

	function fcall( o : Dynamic, f : String, args : Array<Dynamic> ) : Dynamic {
		var callable = get(o,f);
		if( onWork == null ) return call(o,callable,args);
		checkStopped();
		return forwardCall(o,callable,args);
	}

	function call( o : Dynamic, f : Dynamic, args : Array<Dynamic> ) : Dynamic {
		return Reflect.callMethod(o,f,args);
	}

	function cnew( cl : String, args : Array<Dynamic> ) : Dynamic {
		var c = Type.resolveClass(cl);
		if( c == null ) c = resolve(cl);
		return Type.createInstance(c,args);
	}

}
