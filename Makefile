test:
	zig build test
	cd examples && zig build test

examples:
	cd examples && zig build

clean:
	rm -rf .zig-cache zig-out zig-pkg
	rm -rf examples/.zig-cache examples/zig-out examples/zig-pkg
