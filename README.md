# zGameProps (v3.0.0 — Injectionless)

Injectionless per-app system property spoofer for Android (Magisk / KernelSU / APatch).

## Architecture
Unlike v2.x (which injected into app processes via Zygisk to mutate `android.os.Build` via JNI), v3.0.0 executes **zero foreign code inside the game process**:

```text
[Zygote / App Fork]
       │ (postAppSpecialize: reads nice_name, sends PID + pkg over Unix socket, unloads immediately)
       ▼
[/data/adb/zgameprops_daemon.sock]
       │
       ▼
[Root Daemon (/data/adb/zgameprops-daemon/bin/daemon)]
       │ (forks child → nsenter -t <pid> -m -- mount --bind overlay_by_profile/<profile> /dev/__properties__)
       ▼
[Target Game Process] ──► Reads spoofed ro.product.* directly from its own /dev/__properties__ mount namespace
```

## Configuration
- **Targets**: `/data/adb/zgameprops-daemon/conf/targets` (`<package_name>:<profile_name>`)
- **Profiles**: `/data/adb/zgameprops-daemon/conf/profiles/<profile>.prop` (`key=value`)

After editing configs, rebuild the binary property overlays without rebooting:
```sh
su -c sh /data/adb/modules/zgameprops/scripts/build_overlay.sh
```

## Supported Android Versions & Limitations
- **Supported**: Android 7.0 – 16 (`prop_area` magic `0x50494e41`, version `0xfc6ed0ab`).
- **Caveats**:
  - Do **not** spoof `ro.debuggable`, `ro.secure`, or `ro.boot.verifiedbootstate`.
  - Uses per-PID mount namespace bind-mounting (`mountinfo` shows `/dev/__properties__` bind).
