module sand.text;

// "a true agnostic ground, and then only the compiled controls being their own thing shipped to the user"

// The pbt the controls compile from. An engine (-d-version=Floor) is built from the floor, ground's
// tracked controls alone, the same for everyone; make sand builds a sand from everything wind gathered.
// 「[Opus 5.6] SAND_PBTS is each of its files as it was read, under its version (tools/stamp.d).」
version (Floor) {
    enum SAND_TEXT = import(".ctfe/floor");
    enum SAND_PBTS = import(".ctfe/floor.pbts");
} else {
    enum SAND_TEXT = import(".ctfe/sand");
    enum SAND_PBTS = import(".ctfe/sand.pbts");
}
