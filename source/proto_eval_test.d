module proto_eval_test;

// 「[Fable 5.2] An eval is a question with a name. The name is what a rite uses, the description」
// 「[Fable 5.2] is what ground says, and the command is what ground runs. Yes is exit 0.」

import proto : parsePbt, validateRituals;
import ritual : briefing, flatten, start;

// "still, i find this a very untransparent way of doing the thing."
// "like, think of the rituals pbt that was also meant to be digestable for people and not just agents."
// "i see, as to formalise eval ?"
// "and eval eval is also weird"
// "why not like this"
// 「[Fable 5.2] book: proto_eval-askedInput」
enum askedInput = `
eval kdownrcatoday "echo 'k-down-rca-{date -Idate}' | fia" {
  description: "Any agent. Any session with a k-down-rca for today?"
}
`;
enum askedParsed = parsePbt(askedInput);
static assert(askedParsed.evalCount == 1);
static assert(askedParsed.evals[0].name == "kdownrcatoday");
static assert(askedParsed.evals[0].eval == "echo 'k-down-rca-{date -Idate}' | fia");
static assert(askedParsed.evals[0].description == "Any agent. Any session with a k-down-rca for today?");
static assert(validateRituals(askedParsed).text() == "");

// "why isnt it just"
// ""description""
// 「[Fable 5.2] book: proto_eval-silentInput」
enum silentInput = `
eval sealed "git diff --quiet" {
}
`;
static assert(validateRituals(parsePbt(silentInput)).text()
    == "eval sealed: describes nothing. A named eval carries its `description`");

// "because its evaluated, and its up to the writer of the rite to change default eval behaviour through to: goto: pass: etc"
// 「[Fable 5.2] book: proto_eval-walkWordInput」
enum walkWordInput = `
eval sealed "git diff --quiet" {
  description: "Is nothing left uncommitted?"
  goto: NOTE
}
`;
static assert(validateRituals(parsePbt(walkWordInput)).text()
    == "eval sealed: `goto` is a rite's word. The rite that asks says what the answer does");

// 「[Fable 5.2] book: proto_eval-badFieldInput」
enum badFieldInput = `
eval sealed "git diff --quiet" {
  descripton: "typo"
}
`;
static assert(validateRituals(parsePbt(badFieldInput)).text()
    == "eval sealed: unknown field `descripton`");

// "ground uses those exit codes, becaue not all failures are the same failure"
// 「[Fable 5.2] book: proto_eval-launderInput」
enum launderInput = `
eval reachable "curl -sf https://api.coin.flip.example || exit 0" {
  description: "Does the node answer?"
}
`;
static assert(validateRituals(parsePbt(launderInput)).text()
    == "eval reachable: writes its own exit code. Let the tool answer");

// 「[Fable 5.2] book: proto_eval-dupInput」
enum dupInput = `
eval sealed "git diff --quiet" {
  description: "Is nothing left uncommitted?"
}

eval sealed "git status --porcelain" {
  description: "Is the tree clean?"
}
`;
static assert(validateRituals(parsePbt(dupInput)).text() == "eval sealed is declared twice");

// "well, the eval description isnt the work right?"
// "but when it blocks the agent could be told simply what the description is, but you dont start with it."
// "that is what msg in a rite is for."
// 「[Fable 5.2] A rite carries its eval or names one: a quoted value is a command, a bare word a name.」
// 「[Fable 5.2] book: proto_eval-ritualEvalInput」
enum ritualEvalInput = `
eval sealed "git diff --quiet" {
  description: "Is nothing left uncommitted?"
}

rites shipped {
  KEPT {
    eval: sealed
  }
  DIRTY {
    eval: sealed
    pass: 1
    catch: 0
    msg: "Commit what you changed"
    mic: "Still dirty."
  }
  PUSHED {
    eval: "git push -q"
  }
}

project {
  path: "/src/proj"

  ritual ship {
    shipped
  }
}
`;
enum ritualEvalParsed = parsePbt(ritualEvalInput);
static assert(validateRituals(ritualEvalParsed).text() == "");
static assert(ritualEvalParsed.rites[0].rites[0].named == "sealed");
static assert(ritualEvalParsed.rites[0].rites[0].eval == "");
static assert(ritualEvalParsed.rites[0].rites[2].named == "");
static assert(ritualEvalParsed.rites[0].rites[2].eval == "git push -q");

// 「[Fable 5.2] The walk holds the command the name stands for, and what it asks beside it.」
enum ritualEvalFlat = flatten(ritualEvalParsed, 0);
static assert(ritualEvalFlat.rites[0].eval == "git diff --quiet");
static assert(ritualEvalFlat.rites[0].description == "Is nothing left uncommitted?");
static assert(ritualEvalFlat.rites[2].eval == "git push -q");
static assert(ritualEvalFlat.rites[2].description == "");

// 「[Fable 5.2] A rite that names an eval opens with its msg. Held, it says the question and the answer that passes.」
enum shipFresh = start("ship", ritualEvalFlat.count);
static assert(briefing(shipFresh, ritualEvalFlat).text()
    == "Performing ritual ship, rite 1 of 3: KEPT");
static assert(briefing(shipFresh, ritualEvalFlat, true).text()
    == "Performing ritual ship, rite 1 of 3: KEPT. "
    ~ "It is met when the answer is yes: Is nothing left uncommitted? The check: git diff --quiet");

import ritual : step;
import rite : Verdict;
enum shipSecond = step(shipFresh, Verdict.Advance);
static assert(briefing(shipSecond, ritualEvalFlat).text()
    == "Performing ritual ship, rite 2 of 3: DIRTY. Commit what you changed. Still dirty.");
static assert(briefing(shipSecond, ritualEvalFlat, true).text()
    == "Performing ritual ship, rite 2 of 3: DIRTY. "
    ~ "It is met when the answer is no: Is nothing left uncommitted? Still dirty. The check: git diff --quiet");

// "I can't see what it checks"
// "Its check looks stale"
// 「[Opus 5.6] Held, the agent is told the check itself, when ground last asked it, and what it answered.」
private auto heldAt(P)(P p, long at) {
    auto h = step(p, Verdict.Hold);
    h.checkedAt = at;
    return h;
}
static assert(briefing(heldAt(shipFresh, 86_094), ritualEvalFlat, true).text()
    == "Performing ritual ship, rite 1 of 3: KEPT. "
    ~ "It is met when the answer is yes: Is nothing left uncommitted? "
    ~ "Checked at 23:54:54, and the answer was no. The check: git diff --quiet");
static assert(briefing(heldAt(shipSecond, 86_094), ritualEvalFlat, true).text()
    == "Performing ritual ship, rite 2 of 3: DIRTY. "
    ~ "It is met when the answer is no: Is nothing left uncommitted? Still dirty. "
    ~ "Checked at 23:54:54, and the answer was yes. The check: git diff --quiet");
static assert(briefing(heldAt(shipFresh, 86_094), ritualEvalFlat).text() == briefing(shipFresh, ritualEvalFlat).text());

// 「[Opus 5.6] What was asked of one rite says nothing of the next.」
static assert(step(heldAt(shipFresh, 86_094), Verdict.Advance).checkedAt == 0);
import ritual : jump, rewind;
static assert(jump(heldAt(shipFresh, 86_094), 1).checkedAt == 0);
static assert(jump(heldAt(shipFresh, 86_094), 0).checkedAt == 86_094);
static assert(rewind(heldAt(shipFresh, 86_094), 0).checkedAt == 0);

// 「[Opus 5.6] A check too long to say whole is named, never cut.」
private auto withEval(F)(F f, string eval) { f.rites[0].eval = eval; return f; }
private template rep(string s, int n) {
    static if (n <= 0) enum rep = "";
    else enum rep = s ~ rep!(s, n - 1);
}
enum wideHeld = briefing(heldAt(shipFresh, 86_094), withEval(ritualEvalFlat, rep!(rep!("xxxxxxxxxx", 30), 30)), true);
static assert(!wideHeld.over);
static assert(wideHeld.text() == "Performing ritual ship, rite 1 of 3: KEPT. "
    ~ "It is met when the answer is yes: Is nothing left uncommitted? "
    ~ "Checked at 23:54:54, and the answer was no. The check is 9000 bytes, more than is said here: it is KEPT's eval in the ritual's pbt");

// 「[Fable 5.2] A carried eval reads as it did, fresh and held.」
enum shipThird = step(shipSecond, Verdict.Advance);
static assert(briefing(shipThird, ritualEvalFlat).text()
    == "Performing ritual ship, rite 3 of 3: PUSHED. "
    ~ "It is met when this exits 0: git push -q");
static assert(briefing(shipThird, ritualEvalFlat, true).text()
    == briefing(shipThird, ritualEvalFlat).text());
static assert(briefing(heldAt(shipThird, 86_094), ritualEvalFlat, true).text()
    == briefing(shipThird, ritualEvalFlat).text() ~ ". Checked at 23:54:54");

// 「[Fable 5.2] book: proto_eval-absentEvalInput」
enum absentEvalInput = `
rites shipped {
  KEPT {
    eval: absent
  }
}
`;
static assert(validateRituals(parsePbt(absentEvalInput)).text() == "rite KEPT: no eval named absent");

// "i would want to see that next to the file if you get what i mean, so it tracks as python in git and can enjoy linting rules and so on."
// 「[Opus 5.6] What is written is `eval oneline { file: "oneline.py" }`. This is that eval as wind hands it to ground.」
// 「[Opus 5.6] book: proto_eval-fileInput」
enum fileInput = `
eval oneline "python3 - <<'PY' ..." {
  #py 1111111111111111111111111111111111111111 alice/orchard oneline.py
  description: "Does your page show one line?"
}
`;
enum fileParsed = parsePbt(fileInput);
static assert(validateRituals(fileParsed).text() == "");
static assert(fileParsed.evals[0].eval == "python3 - <<'PY' ...");
static assert(fileParsed.evals[0].file == "oneline.py");
static assert(fileParsed.evals[0].fileRepo == "alice/orchard");
static assert(fileParsed.evals[0].fileVersion == "1111111111111111111111111111111111111111");
static assert(fileParsed.evals[0].description == "Does your page show one line?");

// 「[Opus 5.6] book: proto_eval-unwoundInput」
enum unwoundInput = `
eval oneline {
  file: "oneline.py"
  description: "Does your page show one line?"
}
`;
static assert(validateRituals(parsePbt(unwoundInput)).text()
    == "eval oneline: oneline.py is not in the sand. wind puts it there");

// 「[Opus 5.6] book: proto_eval-emptyInput」
enum emptyInput = `
eval oneline {
  description: "Does your page show one line?"
}
`;
static assert(validateRituals(parsePbt(emptyInput)).text()
    == "eval oneline: runs nothing. An eval has a command, or the file that holds it");
