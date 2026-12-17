module pbt_test;

// "project is more common for use availability than just ground"
// 「[Fable 5.2] How ground reads a pbt that other programs read too. The schema and its reader are」
// 「[Fable 5.2] libpbt's, with their own tests.」

import proto : parsePbt, validateOrgs;
import count : countPbt;

private enum reads(string text) = __traits(compiles, { enum p = parsePbt(text); });

// 「[Opus 5.5] No quote or brace in a comment opens or closes anything.」
// 「[Opus 5.5] book: pbt-comments」
enum commented = `
project {
  path: "/p"
  env {
    # it's a "quote, and a } brace
    KEY: "v"
  }
  ritual walk {
    # one " and { here
    walk
  }
}
project {
  path: "/q"
}
`;
static assert(countPbt(commented).totalProjects == 2);
static assert(parsePbt(commented).projectCount == 2);

// 「[Opus 5.5] book: pbt-service」
enum servicing = `
project {
  origin: "o/thing"

  service devkq {
    path: "/var/lib/devkq-tree"
    follows: ["dev-qpsk-stack"]
  }

  service K {
    path: "/var/lib/qntx-tree"
    follows: ["k-stack"]
    requires {
      service_ran_hash devkq {
        health {
          get: "/health"
          status: 200
          for: "30s"
        }
      }
    }
  }
}
`;
static assert(countPbt(servicing).totalProjects == 1);
static assert(parsePbt(servicing).projects[0].origin == "o/thing");

// 「[Opus 5.5] book: pbt-as-written」
enum asWritten = `
project {
  origin: "o/thing"

  service "devkq" {
    path: "/var/lib/devkq-tree"
    follows ["dev-qpsk-stack"]
  }

  service "K" {
    path: "/var/lib/qntx-tree"
    follows ["k-stack"]
    requires {
      service_ran_hash "devkq" {
        health {
          get: "/health"
          status: 200
          for: "30s"
        }
      }
    }
  }
}
`;
static assert(countPbt(asWritten).totalProjects == 1);
static assert(parsePbt(asWritten).projects[0].origin == "o/thing");

// 「[Opus 5.5] A list with no colon is read as one with a colon by every reader, in any block.」
enum colonless = "project \"named\" {\n  origin: \"o/thing\"\n  files [\"a\", \"b\"]\n  service \"x y\" {\n    follows [\"main\"]\n  }\n}\n";
static assert(countPbt(colonless).totalProjects == 1);
static assert(parsePbt(colonless).projects[0].origin == "o/thing");

// 「[Opus 5.5] book: pbt-serve」
enum serving = `
project {
  origin: "Ground-Institute/mycelia"
  path: "/src/mycelia"

  serve {
  }
}
`;
static assert(countPbt(serving).totalProjects == 1);
static assert(parsePbt(serving).projects[0].origin == "Ground-Institute/mycelia");

// 「[Fable 5.2] What another program says in its block is never ground's to know: a word it took up」
// 「[Fable 5.2] today is passed over by a ground built before it.」
enum later = "project {\n  origin: \"a/b\"\n  service x {\n    a_word_of_tomorrow: \"5%\"\n    deeper { y: 1 }\n  }\n  org: O\n}\n";
static assert(reads!later);
static assert(parsePbt(later).projects[0].org == "O");

// 「[Fable 5.2] A word no program has is refused still, and so is a block that does not close.」
static assert(!reads!"project {\n  origin: \"a/b\"\n  servise x {\n  }\n}\n");
static assert(!reads!"project {\n  origin: \"a/b\"\n  contrl {\n  }\n}\n");
static assert(!reads!"project {\n  origin: \"a/b\"\n  service x {\n");

// 「[Opus 5.5] One origin has one path and one org.」
static assert(validateOrgs(parsePbt("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n}\nproject x {\n  origin: \"a/b\"\n  path: \"/p\"\n}\n")).text() == "");
static assert(validateOrgs(parsePbt("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n  path: \"/q\"\n}\n")).text()
    == "project a/b: two blocks of one origin say different paths");
static assert(validateOrgs(parsePbt("org A {\n}\norg B {\n}\nproject {\n  origin: \"a/b\"\n  org: A\n}\nproject {\n  origin: \"a/b\"\n  org: B\n}\n")).text()
    == "project a/b: two blocks of one origin say different orgs");
