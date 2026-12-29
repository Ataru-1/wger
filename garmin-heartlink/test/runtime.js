// Monkey C values and operators for translated code
'use strict';

class WatchError extends Error {} // what a try/catch in the app may catch
class Flt { constructor(v) { this.v = Math.fround(v); } }
class Chr { constructor(v) { this.v = v; } }
class Sym { constructor(name) { this.name = name; } }
class Method { constructor(target, name) { this.target = target; this.name = name; } invoke(...a) { return this.target[this.name](...a); } }
class Bytes {
    constructor(list) { this.list = list.map((x) => (x << 24) >> 24); }
    toBuffer() { return Buffer.from(this.list.map((x) => x & 255)); }
    static from(buffer) { return new Bytes([...buffer]); }
}
class Dict {
    constructor(pairs) { this.map = new Map(); pairs.forEach(([k, v]) => this.set(k, v)); }
    static key(k) { return typeof k === 'number' ? `n${k}` : typeof k === 'string' ? `s${k}` : k instanceof Chr ? `c${k.v}` : k; }
    set(k, v) { this.map.set(Dict.key(k), [k, v]); }
    get(k) { const e = this.map.get(Dict.key(k)); return e ? e[1] : null; }
    opt(name) { for (const [k, v] of this.map.values()) if (k instanceof Sym && k.name === name) return v; return null; }
    entries() { return [...this.map.values()]; }
}
class Base {
    method(sym) {
        if (typeof this[sym.name] !== 'function') throw new Error(`no method ${sym.name}`);
        return new Method(this, sym.name);
    }
}

const symbols = new Map();
const sym = (name) => { if (!symbols.has(name)) symbols.set(name, new Sym(name)); return symbols.get(name); };
const isInt = (x) => typeof x === 'number';
const num = (x) => { if (isInt(x)) return x; if (x instanceof Flt) return x.v; throw new Error(`not a number: ${show(x)}`); };
const show = (x) => (x && x.constructor ? `${x.constructor.name} ${Object.keys(x)}` : String(x));
const math = (f, g) => (a, b) => (isInt(a) && isInt(b) ? f(a, b) | 0 : new Flt((g || f)(num(a), num(b))));
const bits = (f) => (a, b) => { if (!isInt(a) || !isInt(b)) throw new Error('bits of a non-integer'); return f(a, b) | 0; };
const text = (x) => {
    if (typeof x === 'string') return x;
    if (isInt(x)) return String(x);
    if (x instanceof Chr) return x.v;
    if (x instanceof Flt) return x.v.toFixed(6);
    throw new Error(`text of ${show(x)}`);
};
const div = (a, b) => { if (b === 0) throw new Error('division by zero'); return Math.trunc(a / b); };

function format(value, pattern) {
    const m = /^%(0?)(\d*)(?:\.(\d+))?([dxf])$/.exec(pattern);
    let out = m[4] === 'x' ? (value >>> 0).toString(16) : m[4] === 'd' ? String(Math.trunc(num(value))) : num(value).toFixed(m[3]);
    while (out.length < Number(m[2])) out = (m[1] || ' ') + out;
    return out;
}

const same = (a, b) => equals(a, b);
function equals(a, b) {
    if (a instanceof Chr && b instanceof Chr) return a.v === b.v;
    if ((isInt(a) || a instanceof Flt) && (isInt(b) || b instanceof Flt)) return num(a) === num(b);
    return a === b;
}
const range = (from, to, size) => {
    to = to === null || to === undefined ? size : to;
    if (from < 0 || to < from || to > size) throw new Error(`range ${from}..${to} of ${size}`);
    return [from, to];
};

const strings = {
    toNumber: (s) => (/^[-+]?\d+/.test(s) ? parseInt(s, 10) : null),
    length: (s) => [...s].length,
    equals: (s, o) => s === o,
    substring: (s, a, b) => [...s].slice(...range(a, b, [...s].length)).join(''),
    find: (s, o) => { const i = s.indexOf(o); return i < 0 ? null : [...s.slice(0, i)].length; },
    toUpper: (s) => s.toUpperCase(),
    toCharArray: (s) => [...s].map((c) => new Chr(c)),
    toUtf8Array: (s) => [...Buffer.from(s, 'utf8')],
    toString: (s) => s,
};
const numbers = {
    toString: text,
    format,
    abs: (x) => (isInt(x) ? Math.abs(x) : new Flt(Math.abs(x.v))),
    toFloat: (x) => new Flt(num(x)),
    toNumber: (x) => Math.trunc(num(x)) | 0,
    equals,
};
const arrays = {
    size: (a) => a.length,
    add: (a, x) => { a.push(x); return a; },
    addAll: (a, b) => { a.push(...b); return a; },
    indexOf: (a, x) => a.findIndex((y) => same(x, y)),
    slice: (a, from, to) => a.slice(...range(from, to, a.length)),
};
const bytesMethods = {
    size: (b) => b.list.length,
    add: (b, x) => { b.list.push((x << 24) >> 24); return b; },
    addAll: (b, o) => { b.list.push(...o.list); return b; },
    slice: (b, from, to) => new Bytes(b.list.slice(...range(from, to, b.list.length))),
};
const dicts = {
    put: (d, k, v) => d.set(k, v),
    get: (d, k) => d.get(k),
    hasKey: (d, k) => d.map.has(Dict.key(k)),
    size: (d) => d.map.size,
    remove: (d, k) => d.map.delete(Dict.key(k)),
};

function table(o) {
    if (typeof o === 'string') return strings;
    if (isInt(o) || o instanceof Flt) return numbers;
    if (o instanceof Chr) return { toNumber: (c) => c.v.codePointAt(0), toString: (c) => c.v };
    if (Array.isArray(o)) return arrays;
    if (o instanceof Bytes) return bytesMethods;
    if (o instanceof Dict) return dicts;
    return null;
}

const $ = {
    Base, Bytes, Dict, Flt, Sym, WatchError, sym,
    flt: (v) => new Flt(v),
    chr: (v) => new Chr(v),
    bytes: (l) => new Bytes(l),
    dict: (p) => new Dict(p),
    truth(x) { if (typeof x !== 'boolean') throw new Error(`condition is ${show(x)}`); return x; },
    add: (a, b) => (typeof a === 'string' || typeof b === 'string' ? text(a) + text(b) : math((x, y) => x + y)(a, b)),
    sub: math((a, b) => a - b),
    mul: math((a, b) => Math.imul(a, b), (a, b) => a * b),
    div: math(div, (a, b) => a / b),
    mod: bits((a, b) => a % b),
    shl: bits((a, b) => a << b), shr: bits((a, b) => a >> b),
    and: bits((a, b) => a & b), or: bits((a, b) => a | b), xor: bits((a, b) => a ^ b),
    lt: (a, b) => num(a) < num(b), gt: (a, b) => num(a) > num(b),
    le: (a, b) => num(a) <= num(b), ge: (a, b) => num(a) >= num(b),
    eq(a, b) {
        if (typeof a === 'string' && typeof b === 'string') throw new Error('== compares the identity of strings on the watch');
        return equals(a, b);
    },
    ne: (a, b) => !$.eq(a, b),
    has: (o, s) => s.name in o,
    is(x, name, type) {
        switch (name) {
            case 'Number': return isInt(x);
            case 'Float': return x instanceof Flt;
            case 'String': return typeof x === 'string';
            case 'Boolean': return typeof x === 'boolean';
            case 'Array': return Array.isArray(x);
            case 'Dictionary': return x instanceof Dict;
            default: return x instanceof type;
        }
    },
    at(o, k) {
        if (o instanceof Dict) return o.get(k);
        const list = o instanceof Bytes ? o.list : o;
        if (!Array.isArray(list)) throw new Error(`index into ${show(o)}`);
        if (!isInt(k) || k < 0 || k >= list.length) throw new Error(`index ${show(k)} of ${list.length}`);
        return list[k];
    },
    put(o, k, v) {
        if (o instanceof Dict) { o.set(k, v); return v; }
        $.at(o, k);
        if (o instanceof Bytes) o.list[k] = (v << 24) >> 24; else o[k] = v;
        return v;
    },
    member(o, name) {
        if (o === null || o === undefined) throw new Error(`null.${name}`);
        if (!(name in Object(o)) || (table(o) && !(typeof o === 'object' && Object.hasOwn(o, name)))) throw new Error(`no member ${name}`);
        return o[name];
    },
    setMember(o, name, v) { $.member(o, name); o[name] = v; return v; },
    call(o, name, args) {
        if (o === null || o === undefined) throw new Error(`null.${name}()`);
        const t = table(o);
        const f = t ? t[name] : o[name];
        if (typeof f !== 'function') throw new Error(`no method ${name} of ${show(o)}`);
        return t ? f(o, ...args) : f.apply(o, args);
    },
    create(type, args) {
        if (typeof type !== 'function') throw new Error('new of something that is no class');
        const o = new type();
        if (o.$fields) o.$fields.call(o);
        if (o.initialize) o.initialize(...args);
        return o;
    },
    catchable(e) { if (!(e instanceof WatchError)) throw e; },
};

module.exports = $;
