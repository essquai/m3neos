# m3neos
The Modula-3 neos compiler extends [Critical Mass Modula-3](https://github.com/modula3/cm3) to build for additional targets.

The CM3 compiler has two backends: C and Lllvm, which generate C source code and LLVM bitcode, which can then produce executables X86_64 Linux. The m3neos extensions include:
* a Wasm backend, to generate wasm32 code
* a Modula-3 Wasm runtime for Threads and Garbage Collection
* an i686 backend, directly generating 32-bit instructions

## Dependencies

Building m3neos requires:
* clang and LLVM release 22
* python to run the build script
* wasmer 7.5.0 to run all enabled Wasm features
* wasi-sdk release 33 to build for wasm

## Notes

The Wasm implementation encompasses the full set of Modula-3 language
features, including threads via Preview 1, exceptions via exnref,
and also runs the original CM3 garbage collector, unchanged.

The i686 backend code generation works, but presently there is no
compiler runtime for this target; the Linux runtime would, in theory,
work - for 32-bit versions of Linux.

See etc/neopkgy.py for packaging instructions.
