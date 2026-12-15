"""Queries on the current project revision, followed by a single checked edit."""

import json


COMMON = """
fn(S,F) :- construct(S,"FunctionDeclaration",F,_,_).
setting(V,T,K) :- construct(V,"VariableDeclaration","src/tariff.ts",L,_),
    fact("constant",V,K,_,"src/tariff.ts",L), fact("type",V,T,_,"src/tariff.ts",L).
"""

FIELDS = """
probe(S) :- fn(S,"src/index.ts"), ends_with(S,":probe").
field(D,P,T) :- fact("field-path",D,P,_,_,_), fact("field-type",D,T,_,_,_).
"""

ROUND1 = COMMON + FIELDS + """
line(P,T) :- construct(V,"VariableDeclaration","src/index.ts",_,_), ends_with(V,":line"),
    fact("value-field",V,D,_,_,_), field(D,P,T).
? line(P,T).
target(D,F) :- fn(S,"src/index.ts"), ends_with(S,":forecast"), calls(S,D), fn(D,F).
allowance(T,K) :- setting(V,T,K), ends_with(V,":freeUnits").
? target(D,F).
? allowance(T,K).
"""

ROUND2 = COMMON + """
direct(S,F) :- fn(D,"src/tariff.ts"), ends_with(D,":overage"), calls(S,D), fn(S,F).
operand(S,D,F) :- fn(S,F), F = "src/invoice.ts", ends_with(S,":net"),
    fact_span("binary-operator",S,">",_,"resolved",F,L,C,EL,EC),
    fact_span("left-binding",S,D,_,"resolved",F,L,C,EL,EC), construct(D,"Parameter",F,_,_).
shorthand(S,D,F) :- fn(S,F), fn(B,"src/plan.ts"), ends_with(B,":breakdown"),
    fact_span("calls",S,B,_,"resolved",F,SL,SC,EL,EC),
    fact_span("reads",S,D,_,"resolved",F,L,C,L,E), L = SL, L = EL, C > SC, E < EC,
    construct(D,"Parameter",F,_,_), ends_with(D,":units").
? direct(S,F).
? operand(S,D,F).
? shorthand(S,D,F).
"""

ROUND3 = COMMON + FIELDS + """
result(P,T) :- fn(S,"src/invoice.ts"), ends_with(S,":invoice"),
    fact("return-field",S,D,_,_,_), field(D,P,T).
? result(P,T).
fromprobe(S) :- probe(S).
fromprobe(D) :- fromprobe(S), calls(S,D).
totariff(D) :- fn(D,"src/tariff.ts"), ends_with(D,":excessFee").
totariff(S) :- totariff(D), calls(S,D).
pathstep(S,F,D,G) :- fromprobe(S), calls(S,D), totariff(D), fn(S,F), fn(D,G).
price(K) :- setting(V,_,K), ends_with(V,":unitRate").
credit(K) :- probe(S), fact("references",S,D,_,_,_), ends_with(D,":credit"),
    fact("constant",D,K,_,_,_).
? pathstep(S,F,D,G).
? price(K).
? credit(K).
"""


def query(api, program):
    rows = {}
    for line in api.query("datalog", "-e", program).splitlines():
        if line.startswith("### line "):
            current = rows[line.rsplit(": ", 1)[1]] = []
        elif line and not line.startswith("("):
            current.append(line.split("\t"))
    return rows


def name(symbol):
    return symbol.rsplit(":", 1)[-1]


def declaration(symbol, file):
    return file.removeprefix("src/") + "#" + name(symbol)


def parameter(row):
    owner, binding, file = row[:3]
    return declaration(owner, file) + "." + name(binding)


def leaves(rows):
    return {".".join(json.loads(path)): typ for path, typ in rows}


def replace(file, symbol, old, new):
    return dict(op="replace-expression", file=file, symbol=symbol, old=old, expression=new)


def solve(api, round_no):
    tariff = "src/tariff.ts"
    index = "src/index.ts"
    billing = "src/invoice.ts"
    if round_no == 1:
        rows = query(api, ROUND1)
        [(typ, old)] = rows["allowance"]
        answer = dict(q1=declaration(*rows["target"][0]), q2=typ,
                      q3=leaves(rows["line"])["usage.units"])
        edits = [replace(tariff, "freeUnits", old, "6")]
    elif round_no == 2:
        rows = query(api, ROUND2)
        [operand] = rows["operand"]
        [shorthand] = rows["shorthand"]
        answer = dict(q1=sorted(declaration(*r) for r in rows["direct"]),
                      q2=parameter(operand),
                      q3=parameter(shorthand))
        edits = [dict(op="rename", file=tariff, symbol="overage", name="excessFee")]
    elif round_no == 3:
        rows = query(api, ROUND3)
        edges = {declaration(s, f) + "->" + declaration(d, g)
                 for s, f, d, g in rows["pathstep"]}
        credit = json.loads(rows["credit"][0][0])
        line = api.observe(billing, "invoice", [6])
        billed = line["usage"]["billed"]
        amounts = [line["base"], billed, api.observe(billing, "net", [billed, credit]),
                   api.observe(index, "forecast", [6]), api.observe(index, "probe", [6])]
        answer = dict(q1=sorted(edges), q2=leaves(rows["result"]), q3=amounts)
        edits = [
            replace(tariff, "unitRate", rows["price"][0][0], "4"),
            replace(index, "forecast", "units + 1", "units + 2"),
            replace(index, "probe", "line.base + net(line.usage.billed, credit) + forecast(units)",
                    "line.base + net(line.usage.billed + forecast(units), credit)"),
        ]
    else:
        raise ValueError(round_no)
    api.edit(edits)
    return answer
