# Minimal copy of the project's nthr_wasi.s pattern (own wasi_thread_start).
# struct ctx { u32 stack_top @0; u32 ended @4; ... }
	.globaltype __stack_pointer, i32
	.functype thr_main (i32, i32) -> ()
	.hidden thr_main
	.globl wasi_thread_start
	.export_name wasi_thread_start, wasi_thread_start
	.section .text.wasi_thread_start,"",@
wasi_thread_start:
	.functype wasi_thread_start (i32, i32) -> ()
	local.get 1
	i32.load 0
	global.set __stack_pointer
	local.get 0
	local.get 1
	call thr_main
	local.get 1
	i32.const 1
	i32.atomic.store 4
	local.get 1
	i32.const 1
	memory.atomic.notify 4
	drop
	end_function
