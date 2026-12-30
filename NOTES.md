# Engineering & Anti-Cheat Detection Notes (v3.0.0)

## Design Choices
1. **Zero In-Process Code Execution**: `hook.cpp` only reads `args->nice_name` during `postAppSpecialize`, writes 4 bytes (PID) + package name to `/data/adb/zgameprops_daemon.sock`, and requests `DLCLOSE_MODULE_LIBRARY`. No JNI field reflection or native hooks ever run in the target app.
2. **Forked `nsenter` Isolation**: The daemon never switches its own mount namespace (`setns`). Instead, it forks a short-lived worker that runs `nsenter -t <pid> -m -- mount --bind <profile_dir> /dev/__properties__` and exits immediately.
3. **Bionic `prop_area` Patching**: Android caches system properties in shared memory-mapped files under `/dev/__properties__` (`magic = 0x50494e41`). Modifying an overlay copy preserves global system properties while presenting spoofed values to `getprop` and `__system_property_get` inside the target app's mount namespace.

## Anti-Cheat Signal Trade-Offs
- **Eliminated**: Foreign `.so` mappings in `/proc/<pid>/maps`, modified `android.os.Build` static fields post-Zygote fork, anonymous `rwxp` memory regions, and `ptrace` attachment.
- **Residual Surface (`mountinfo`)**: `nsenter` bind-mounting creates a bind mount entry for `/dev/__properties__` visible in `/proc/<pid>/mountinfo`.
- **v1.1 Roadmap (Kernel VFS Redirection)**: On custom kernels with NoMount / SUSFS VFS path redirection, replace `mount --bind` in `daemon.cpp` with a kernel ioctl/path redirect mapping `/dev/__properties__` -> `overlay_by_profile/<profile>` per-UID or per-PID so `/proc/<pid>/mountinfo` remains completely clean.
