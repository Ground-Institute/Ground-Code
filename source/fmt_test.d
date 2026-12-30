module fmt_test;

// "it almost feels like we should want a ground fmt"
// One canonical layout for pbt: a block header on its own line, one field
// per line, two spaces per level, the closing brace on its own line.

import fmt : formatPbt;

// A one-line group is the same group, set the way every well-set fixture
// in the book already is. These inputs are strings, not fixtures: what fmt
// reads badly on purpose is not an example of anything.
enum oneLine = q"EOS
rites a { shared { eval: "true" }  shared { eval: "true" } }
EOS";
enum oneLineSet = q"EOS
rites a {
  shared {
    eval: "true"
  }
  shared {
    eval: "true"
  }
}
EOS";
static assert(formatPbt(oneLine).text() == oneLineSet);

// What is already canonical comes back unchanged, so fmt is a fixed point.
enum canon =
    "project {\n"
    ~ "  path: \"/src/proj\"\n"
    ~ "\n"
    ~ "  env {\n"
    ~ "    api: \"https://api.coin.flip.example\"\n"
    ~ "  }\n"
    ~ "\n"
    ~ "  ritual probe {\n"
    ~ "    parity { row: \"watchers\" }\n"
    ~ "    live\n"
    ~ "  }\n"
    ~ "}\n";
static assert(formatPbt(canon).text() == canon);

// A comment stays where it was written: on its own line at the depth it
// sits in, or after the field it follows.
enum commented =
    "# The whole file.\n"
    ~ "scope {\n"
    ~ "    # Where it stands.\n"
    ~ "    path: \"/\"   # the root\n"
    ~ "}\n";
static assert(formatPbt(commented).text() ==
    "# The whole file.\n"
    ~ "scope {\n"
    ~ "  # Where it stands.\n"
    ~ "  path: \"/\"  # the root\n"
    ~ "}\n");

// A blank line is a break the author meant, kept as one. Several are one.
enum spaced = "scope {\n  path: \"/\"\n\n\n\n  event: \"Stop\"\n}\n";
static assert(formatPbt(spaced).text() == "scope {\n  path: \"/\"\n\n  event: \"Stop\"\n}\n");

// A list that fits on its line stays on it; one that does not is one item
// per line, the way project files are written.
enum shortList = "permission {\n  allow: [\"go build*\",   \"go test*\"]\n}\n";
static assert(formatPbt(shortList).text() == "permission {\n  allow: [\"go build*\", \"go test*\"]\n}\n");
enum longList = "project {\n  files: [\"source/main.d\", \"source/proto.d\", \"controls/controls.pbt\", \"source/routes.d\"]\n}\n";
static assert(formatPbt(longList).text() ==
    "project {\n"
    ~ "  files: [\n"
    ~ "    \"source/main.d\",\n"
    ~ "    \"source/proto.d\",\n"
    ~ "    \"controls/controls.pbt\",\n"
    ~ "    \"source/routes.d\"\n"
    ~ "  ]\n"
    ~ "}\n");

// A value is never touched: a backtick command with braces and a hash in it
// is copied as it is.
enum tricky = q"EOS
rites r {
  x { eval: `awk '{print $1}' # not a comment` }
}
EOS";
enum trickySet = q"EOS
rites r {
  x {
    eval: `awk '{print $1}' # not a comment`
  }
}
EOS";
static assert(formatPbt(tricky).text() == trickySet);

// An attestation's attributes are JSON, carried whole and reindented.
enum attrs = "attestation {\n  subject: \"x\"\n  attributes: {\n        \"a\": 1,\n        \"b\": \"c\"\n      }\n}\n";
static assert(formatPbt(attrs).text() ==
    "attestation {\n  subject: \"x\"\n  attributes: {\n    \"a\": 1,\n    \"b\": \"c\"\n  }\n}\n");

// A reference with values is one line, since it is one reference.
enum reference = "project {\n  ritual r {\n    parity {\n      row: \"watchers\"\n    }\n  }\n}\n";
static assert(formatPbt(reference).text() ==
    "project {\n  ritual r {\n    parity { row: \"watchers\" }\n  }\n}\n");

// A rule in a models block is a condition and the model it picks, one line. Set
// apart, the model reads as the block's own plain model.
enum rules = "models {\n  model: \"opus\"\n  five_hour: \">90\"\n  model: \"haiku\"\n"
    ~ "  seven_day: \">80\"   model: \"sonnet\"\n}\n";
static assert(formatPbt(rules).text() ==
    "models {\n  model: \"opus\"\n  five_hour: \">90\"  model: \"haiku\"\n"
    ~ "  seven_day: \">80\"  model: \"sonnet\"\n}\n");

// A plan rule is a rule too, and the canonical form comes back unchanged.
enum planRule = "models {\n  plan: \"pro\"  model: \"sonnet\"\n}\n";
static assert(formatPbt(planRule).text() == planRule);

// include names a file and carries no colon.
static assert(formatPbt("include   \"other.pbt\"\n").text() == "include \"other.pbt\"\n");

// "costgated: w<70;f<30; {"
// book: fmt-formatPbt
enum gated = "rites orchard {\n  costgated: w<70;f<30; {\n    CHERRY {\n      run: \"test -f WILLOW.md\"\n    }\n  }\n}\n";
static assert(formatPbt(gated).text() == gated);
static assert(formatPbt("rites orchard {\n  costgated:   w<70;f<30;   {\n    CHERRY {\n      run: \"x\"\n    }\n  }\n}\n").text()
    == "rites orchard {\n  costgated: w<70;f<30; {\n    CHERRY {\n      run: \"x\"\n    }\n  }\n}\n");

// 「[Opus 5.5] A quoted name is a block's name, and a list with no colon stays as it is written.」
enum asWritten = "project {\n  service \"devkq\" {\n    follows [\"dev-qpsk-stack\"]\n  }\n}\n";
static assert(formatPbt(asWritten).text() == asWritten);
static assert(formatPbt("project {\n  service   \"K\"   {\n    follows   [ \"k-stack\" ,\"main\" ]\n  }\n}\n").text()
    == "project {\n  service \"K\" {\n    follows [\"k-stack\", \"main\"]\n  }\n}\n");

// "and eval eval is also weird"
// "why not like this"
// 「[Fable 5.2] An eval's head is its name and its command on one line, the command as written.」
enum evalHead = q"EOS
eval   sealed    "git diff --quiet"   { description: "Is nothing left uncommitted?" }
EOS";
enum evalHeadSet = q"EOS
eval sealed "git diff --quiet" {
  description: "Is nothing left uncommitted?"
}
EOS";
static assert(formatPbt(evalHead).text() == evalHeadSet);
static assert(formatPbt(evalHeadSet).text() == evalHeadSet);

// 「[Opus 5.6] An eval whose command is in a file has a head as any block's, and the file is a field in it.」
enum evalFile = q"EOS
eval   oneline   { file:   "oneline.py"
   description: "One line?" }
EOS";
enum evalFileSet = q"EOS
eval oneline {
  file: "oneline.py"
  description: "One line?"
}
EOS";
static assert(formatPbt(evalFile).text() == evalFileSet);
static assert(formatPbt(evalFileSet).text() == evalFileSet);
