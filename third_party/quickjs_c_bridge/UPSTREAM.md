# QuickJS C bridge

Vendored from [abner/quickjs-c-bridge](https://github.com/abner/quickjs-c-bridge)
commit `7204d9b` with QuickJS `2021-03-27`.

The Linux build compiles the bridge for the current architecture instead of
using the x64-only binary shipped by `flutter_js`. Internal symbols are hidden
and linked with `-Bsymbolic-functions` because `libmpv` loads `libmujs`, which
also exports symbols such as `js_malloc` with an incompatible ABI.

## License

- QuickJS (`quickjs/`): MIT, see the file headers (Copyright (c) 2017 Fabrice Bellard, Copyright (c) 2018 Charlie Gordon).
- The bridge code (`libfastdev_quickjs_runtime.cpp` and friends): the upstream repository does not state a license.
  It is only built on Linux; the Windows release uses the prebuilt `quickjs_c_bridge.dll` shipped with the
  `flutter_js` package (MIT). Until upstream states a license, treat this directory as not covered by
  Moduo's AGPL-3.0.
