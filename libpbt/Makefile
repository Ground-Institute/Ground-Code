# 「[Fable 5.2] The pbt reader's own tests: the three modules and what said.d hands its Errors to, and nothing」
# 「[Fable 5.2] of ground's parser. A program that has its own sacred_error names where it stands.」
SACRED_ERROR ?= ../source
.PHONY: test
test:
	mkdir -p build
	ldc2 -unittest -main -I=. -I=$(SACRED_ERROR) -i -od=build -of=build/pbt-test pbt_test.d
	build/pbt-test
