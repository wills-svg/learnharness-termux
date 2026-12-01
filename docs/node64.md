# Native arm64 Node on a 32-bit-ABI device

Facts (verified on this device, do not re-derive):

- Kernel is 64-bit and **does** exec aarch64 ELF. `uname -m` shows `armv8l`,
  `ro.product.cpu.abilist` shows only `armeabi-v7a` — that limits *Android
  packages*, not ELF execution.
- What fails is the **dynamic** path: an arm64 binary's baked interpreter
  (`/lib/ld-musl-aarch64.so.1`) cannot exist here (no root, no
  `/system/bin/linker64`). The error is `required file not found` (ENOENT),
  **not** "Exec format error".

## Install

1. Fetch `node-v22.x-linux-arm64-musl` from nodejs.org. In its `index.json`
   the aarch64 musl build is the key `linux-arm64-musl` inside `files`.
2. Extract `libgcc_s.so.1` from Alpine `libgcc` into a sibling dir.
3. **Patch seccomp**: this kernel rejects the io_uring/statx syscalls uv
   probes at startup.
   - `uv__io_uring_setup` → `mov w0,#-1; ret` (`0x12800000`, `0xd65f03c0`)
   - the two `bl syscall` sites that reach it → `0x12800000`
   - `uv__fs_statx`'s `cbnz` → unconditional `b`
   All three failures are fatal before the event loop starts.
4. `patchelf --set-interpreter $MUSL/lib/ld-musl-aarch64.so.1 node64`.
   This shifts the first LOAD segment so `vaddr == fileoff + 0x3F0000`.
5. Point the loader at libgcc. **Do not** use `patchelf --set-rpath` on this
   binary — it corrupts it. Write the `DT_RPATH` entry by hand instead (tag 15
   in the dynamic string table).

Worked example of the RPATH slot on this build: dynamic entry #27 at
`0x5ffdfd0 + 27*16` → tag `15`, value `0x77ad58`; the string at `0xaae8e0`.

## DNS

musl reads no `/etc/resolv.conf` on Android. The loader is patched to read
`/sdcard/r.conf`, so:

```sh
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /sdcard/r.conf
```

Verify: `node64 -e 'fetch("https://example.com").then(r=>console.log(r.status))'`

## Do not

- Do not use qemu. Native execution works; emulation only adds failure modes.
- Do not `patchelf --set-rpath` the arm64 Node (it corrupts the binary).
  It *is* safe on the 32-bit Node bundled into the APK — do not conflate them.
