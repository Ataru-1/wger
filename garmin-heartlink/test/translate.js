// Translates the Monkey C watch source to JavaScript, so that the real code can run without a watch.
// Covers only what this app uses. It is stricter than the watch where that finds mistakes: an unknown
// name, a missing member, a null access or an index outside of an array throws.
'use strict';
const fs = require('fs');
const path = require('path');
const plugin = require('@markw65/prettier-plugin-monkeyc');
const parser = (plugin.parsers || plugin.default.parsers).monkeyc;

const SOURCE = path.join(__dirname, '..', 'watch', 'source');

function translate(files, background) {
    const modules = [];
    const classes = [];
    for (const [file, text] of files) {
        for (const node of parser.parse(text, {}, {}).body) {
            if (background && !isBackground(node)) continue;
            if (node.type === 'ModuleDeclaration') modules.push(node);
            else if (node.type === 'ClassDeclaration') classes.push(node);
            else if (!['ImportModule', 'Using'].includes(node.type)) throw new Error(`${file}: ${node.type}`);
        }
    }
    const known = new Set(classes.map((c) => c.id.name));
    const sorted = [];
    const visit = (c) => {
        if (sorted.includes(c)) return;
        const parent = c.superClass && last(c.superClass);
        if (known.has(parent)) visit(classes.find((x) => x.id.name === parent));
        sorted.push(c);
    };
    classes.forEach(visit);
    return modules.map(moduleCode).join('\n') + sorted.map(classCode).join('\n') + modules.map(moduleInit).join('\n');
}

const last = (n) => (n.type === 'Identifier' ? n.name : last(n.property));
const strip = (n) => (n.type === 'BinaryExpression' && n.operator === 'as' ? strip(n.left) : n);

function functionCode(node, superName) {
    const names = node.params.map((p) => strip(p).name);
    return `function(${names.join(',')}){${arity(node)}const self=this;${body(node.body, superName)}}`;
}
const arity = (node) => `if(arguments.length!==${node.params.length})throw new Error('wrong number of arguments: ${node.id.name}');`;

function moduleCode(node) {
    return `G.${node.id.name}={};`;
}

function moduleInit(node) {
    const m = `G.${node.id.name}`;
    const lines = [];
    for (const item of node.body.body) {
        if (item.type === 'FunctionDeclaration') lines.push(`${m}.${item.id.name}=${functionCode(item)};`);
    }
    for (const item of node.body.body) {
        if (item.type === 'VariableDeclaration') {
            for (const d of item.declarations) lines.push(`${m}.${strip(d.id).name}=${d.init ? expr(d.init) : 'null'};`);
        }
    }
    return `with(${m}){${lines.join('\n')}}`;
}

function classCode(node) {
    const name = node.id.name;
    const parent = node.superClass ? expr(node.superClass) : '$.Base';
    const superName = node.superClass ? last(node.superClass) : null;
    const fields = [];
    const lines = [];
    for (const { item } of node.body.body) {
        const isStatic = item.attrs && item.attrs.access && item.attrs.access.includes('static');
        if (item.type === 'FunctionDeclaration') {
            const target = isStatic ? `C.${item.id.name}` : `C.prototype.${item.id.name}`;
            const inner = isStatic ? functionCode(item, superName) : functionCode(item, superName).replace('const self=this;', 'const self=this;with(self){') + '';
            lines.push(`${target}=${isStatic ? inner : inner.slice(0, -1) + '}}'};`);
        } else if (item.type === 'VariableDeclaration') {
            for (const d of item.declarations) {
                const value = d.init ? expr(d.init) : 'null';
                if (isStatic) lines.push(`C.${strip(d.id).name}=${value};`);
                else fields.push(`self.${strip(d.id).name}=${value};`);
            }
        }
    }
    return `G.${name}=(function(){const P=${parent};class C extends P{};const S=P.prototype;` +
        `C.prototype.$fields=function(){const self=this;if(S.$fields)S.$fields.call(self);with(self){${fields.join('')}}};` +
        `with(C){${lines.join('\n')}}return C;})();`;
}

function body(node, superName) {
    return node.body.map((n) => stmt(n, superName)).join('\n');
}

function stmt(n, s) {
    if (!n) return ';';
    const e = (x) => expr(x, s);
    switch (n.type) {
        case 'BlockStatement': return `{${body(n, s)}}`;
        case 'VariableDeclaration': return `let ${n.declarations.map((d) => `${strip(d.id).name}=${d.init ? e(d.init) : 'null'}`).join(',')};`;
        case 'ExpressionStatement': return `${e(n.expression)};`;
        case 'ReturnStatement': return `return ${n.argument ? e(n.argument) : ''};`;
        case 'BreakStatement': return 'break;';
        case 'ContinueStatement': return 'continue;';
        case 'IfStatement': return `if($.truth(${e(n.test)}))${stmt(n.consequent, s)}${n.alternate ? ` else ${stmt(n.alternate, s)}` : ''}`;
        case 'WhileStatement': return `while($.truth(${e(n.test)}))${stmt(n.body, s)}`;
        case 'ForStatement': {
            const init = n.init ? (n.init.type === 'VariableDeclaration' ? stmt(n.init, s) : `${e(n.init)};`) : ';';
            return `for(${init}$.truth(${e(n.test)});${e(n.update)})${stmt(n.body, s)}`;
        }
        case 'SwitchStatement': {
            const cases = n.cases.map((c) => `${c.test ? `case $.eq($v,${e(c.test)})` : 'default'}:${c.consequent.map((x) => stmt(x, s)).join('')}`);
            return `{const $v=${e(n.discriminant)};switch(true){${cases.join('')}}}`;
        }
        // A bug in the program must not hide in a catch: only errors of the watch are caught
        case 'TryStatement': return `try${stmt(n.block, s)}catch($e){$.catchable($e);let ${strip(n.handler.param).name}=$e;${body(n.handler.body, s)}}`;
        default: throw new Error(`statement ${n.type}`);
    }
}

const BINARY = { '+': 'add', '-': 'sub', '*': 'mul', '/': 'div', '%': 'mod', '<<': 'shl', '>>': 'shr', '&': 'and', '|': 'or', '^': 'xor', '<': 'lt', '>': 'gt', '<=': 'le', '>=': 'ge', '==': 'eq', '!=': 'ne' };

function assign(target, value, s) {
    target = strip(target);
    if (target.type === 'Identifier') return `(${target.name}=${value})`;
    if (target.computed) return `$.put(${expr(target.object, s)},${expr(target.property, s)},${value})`;
    return `$.setMember(${expr(target.object, s)},'${target.property.name}',${value})`;
}

function expr(n, s) {
    const e = (x) => expr(x, s);
    switch (n.type) {
        case 'Literal':
            if (n.value === null) return 'null';
            if (typeof n.value === 'boolean') return String(n.value);
            if (n.raw[0] === "'") return `$.chr(${JSON.stringify(n.value)})`;
            if (typeof n.value === 'string') return JSON.stringify(n.value);
            return /^0x/i.test(n.raw) || !/[.fd]/.test(n.raw) ? `(${Number(n.value)}|0)` : `$.flt(${n.value})`;
        case 'Identifier': return n.name === 'Lang' ? 'G.Lang' : n.name;
        case 'ThisExpression': return 'self';
        case 'ParenthesizedExpression': return e(n.expression);
        case 'UnaryExpression':
            if (n.operator === ':') return `$.sym('${n.argument.name}')`;
            if (n.operator === '!') return `!$.truth(${e(n.argument)})`;
            if (n.operator === '-') return `$.sub(0,${e(n.argument)})`;
            throw new Error(`unary ${n.operator}`);
        case 'BinaryExpression':
            if (n.operator === 'as') return e(n.left);
            if (n.operator === 'has') return `$.has(${e(n.left)},${e(n.right)})`;
            if (n.operator === 'instanceof') return `$.is(${e(n.left)},'${last(n.right)}',${/^(Number|Float|String|Array|Dictionary|Boolean)$/.test(last(n.right)) ? 'null' : e(n.right)})`;
            return `$.${BINARY[n.operator]}(${e(n.left)},${e(n.right)})`;
        case 'LogicalExpression': {
            const op = { and: '&&', or: '||' }[n.operator] || n.operator;
            return `($.truth(${e(n.left)})${op}$.truth(${e(n.right)}))`;
        }
        case 'ConditionalExpression': return `($.truth(${e(n.test)})?${e(n.consequent)}:${e(n.alternate)})`;
        case 'AssignmentExpression':
            if (n.operator === '=') return assign(n.left, e(n.right), s);
            return assign(n.left, `$.${BINARY[n.operator.slice(0, -1)]}(${e(strip(n.left))},${e(n.right)})`, s);
        case 'UpdateExpression': return assign(n.argument, `$.${n.operator === '++' ? 'add' : 'sub'}(${e(n.argument)},1)`, s);
        case 'MemberExpression':
            return n.computed ? `$.at(${e(n.object)},${e(n.property)})` : `$.member(${e(n.object)},'${n.property.name}')`;
        case 'ArrayExpression': return n.byte ? `$.bytes([${n.elements.map(e).join(',')}])` : `[${n.elements.map(e).join(',')}]`;
        case 'SizedArrayExpression': return n.byte ? `$.bytes(new Array(${e(n.size)}).fill(0))` : `new Array(${e(n.size)}).fill(null)`;
        case 'ObjectExpression': return `$.dict([${n.properties.map((p) => `[${e(p.key)},${e(p.value)}]`).join(',')}])`;
        case 'NewExpression': return `$.create(${e(n.callee)},[${n.arguments.map(e).join(',')}])`;
        case 'CallExpression': {
            const args = n.arguments.map(e).join(',');
            const c = strip(n.callee);
            if (c.type === 'Identifier') return `${c.name}(${args})`;
            if (s && c.object.type === 'Identifier' && c.object.name === s) return `S.${c.property.name}.call(self,${args})`.replace(',)', ')');
            return `$.call(${e(c.object)},'${c.property.name}',[${args}])`;
        }
        default: throw new Error(`expression ${n.type}`);
    }
}

const cached = {};

const isBackground = (node) => ((node.attrs && node.attrs.attributes && node.attrs.attributes.elements) || []).some((e) => (e.argument || {}).name === 'background');

//! edit(name, text) may change the source, to check that a test notices. background: only what the
//! watch loads for the background part
function load(edit, background = false) {
    if (!edit && cached[background]) return cached[background];
    const files = fs.readdirSync(SOURCE).filter((f) => f.endsWith('.mc')).sort()
        .map((f) => [f, fs.readFileSync(path.join(SOURCE, f), 'utf8')])
        .map(([f, text]) => [f, edit ? edit(f, text) : text]);
    const js = translate(files, background);
    const compiled = new Function('$', 'G', `with(G){${js}}return G;`);
    if (!edit) cached[background] = compiled;
    return compiled;
}

module.exports = { load };
